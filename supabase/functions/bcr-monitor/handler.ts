// Surveillance de BCR (migration 62). Un passage : contrôles en base, essais des lectures publiques de l'app,
// erreurs récentes des journaux, puis courriels d'alerte. L'appel ne porte ni paramètre ni droit : la base
// n'accorde qu'un passage toutes les 4 minutes, un appel de plus ne fait donc rien.
import { mail, type Incident } from './mail.ts'
import { LOGS_SQL, appFindings, type LogRow } from './logs.ts'

export type Env = { base: string, secret: string, publishable: string, resendKey: string, logsToken: string,
  staging: string, prod: string }
export type Finding = { key: string, severity: 'critical' | 'warning', title: string, impact: string, action: string,
  details: [string, string][], first_event_at?: string, last_event_at?: string, events?: string[] }

const AGENT = 'BCR-monitor'
const SLOW = 3000
const send = (data: object, status = 200) =>
  Response.json(data, { status, headers: { 'Cache-Control': 'private, no-store' } })
const clock = (d: Date) => new Intl.DateTimeFormat('fr-CA', { timeZone: 'America/Toronto', dateStyle: 'medium', timeStyle: 'medium' }).format(d)

type Probe = { key: string, name: string, impact: string, url: string, body?: object, json: boolean }
// Mêmes lectures que l'app pour un invité. Le site n'est essayé que depuis la production.
export function probes(env: Env): Probe[] {
  const rpc = (key: string, name: string, impact: string, fn: string, body: object): Probe =>
    ({ key, name, impact, url: env.base + '/rest/v1/rpc/' + fn, body, json: true })
  const list = [
    rpc('rankings', 'Les classements', 'Les joueurs ne voient plus les classements dans l\'app.', 'bcr_rankings_v1',
      { p_board: 'MS', p_scope: 'canada', p_area: null, p_age: null, p_limit: 5, p_offset: 0, p_snapshot: null }),
    rpc('search', 'La recherche de joueurs', 'Les joueurs ne peuvent plus chercher ni associer une fiche.', 'bcr_find_profiles_v1',
      { p_query: 'li', p_limit: 5, p_offset: 0 }),
    rpc('home', 'L\'accueil de l\'app', 'L\'accueil de l\'app est vide ou en erreur.', 'bcr_home_announcements_v1', { p_locale: 'fr' }),
    { key: 'auth', name: 'La connexion', impact: 'Personne ne peut se connecter ni créer un compte.',
      url: env.base + '/auth/v1/health', json: false }
  ]
  if (env.base === env.prod) list.push({ key: 'site', name: 'Le site bcrapp.ca',
    impact: 'Le site ne s\'ouvre plus. Les nouveaux comptes ne peuvent pas confirmer leur adresse courriel.',
    url: 'https://bcrapp.ca/confirmer', json: false })
  return list
}

export function createHandler(env: Env, http: typeof fetch, wait = (ms: number) => new Promise<void>(r => setTimeout(r, ms))) {
  const label = env.base === env.prod ? '' : '[STAGING] '
  function headers(key: string) {
    const h = new Headers({ apikey: key, 'Content-Type': 'application/json', 'User-Agent': AGENT })
    if (key.startsWith('eyJ')) h.set('Authorization', 'Bearer ' + key)
    return h
  }
  async function rpc(name: string, params: object) {
    const r = await http(env.base + '/rest/v1/rpc/' + name, { method: 'POST', headers: headers(env.secret),
      body: JSON.stringify(params), signal: AbortSignal.timeout(15000) })
    if (!r.ok) throw Error(name + ':' + r.status)
    const data = await r.json()
    if (!data.ok) throw Error(name + ':refused')
    return data
  }

  async function once(p: Probe) {
    const start = Date.now(), at = new Date()
    let status = 0, error = ''
    try {
      const own = p.url.startsWith(env.base + '/')
      const r = await http(p.url, { method: p.body ? 'POST' : 'GET', signal: AbortSignal.timeout(10000),
        headers: own ? headers(env.publishable) : { 'User-Agent': AGENT }, ...(p.body ? { body: JSON.stringify(p.body) } : {}) })
      status = r.status
      const text = await r.text()
      if (!r.ok) error = text.slice(0, 400) || 'réponse vide'
      else if (p.json) { try { if (JSON.parse(text)?.ok !== true) error = text.slice(0, 400) } catch { error = 'réponse illisible' } }
    } catch (e) { error = (e as Error)?.name === 'TimeoutError' ? 'aucune réponse après 10 secondes' : 'connexion impossible' }
    const ms = Date.now() - start
    return { at, status, error, ms, bad: error !== '' || ms > SLOW }
  }
  // Deux échecs de suite à 15 secondes d'écart : un ralentissement passager n'est pas une panne.
  async function probe(p: Probe): Promise<Finding | null> {
    const first = await once(p)
    if (!first.bad) return null
    await wait(15000)
    const second = await once(p)
    if (!second.bad) return null
    const down = second.error !== '' || first.error !== ''
    const show = (r: typeof first) => `${clock(r.at)} · code ${r.status || 'aucun'} · ${(r.ms / 1000).toFixed(1).replace('.', ',')} s`
    return { key: 'probe:' + p.key, severity: down ? 'critical' : 'warning',
      title: p.name + (down ? ' ne répond pas correctement' : ' : réponse très lente'),
      impact: down ? p.impact : 'L\'app attend longtemps et peut afficher une erreur.',
      action: 'Ouvre l\'app pour vérifier, puis https://status.supabase.com. Si le problème continue, transmets ce message à Claude.',
      details: [['Message d\'erreur', second.error || first.error || 'aucun, mais réponse lente'], ['Premier essai', show(first)],
        ['Deuxième essai', show(second)], ['Adresse', p.url]] }
  }

  // Journaux du projet : ce que de vrais utilisateurs ont subi, même une seule fois.
  async function logs(from: string, to: string): Promise<{ state: string, findings: Finding[] | null }> {
    if (!env.logsToken) return { state: 'missing', findings: null }
    const ref = new URL(env.base).hostname.split('.')[0]
    const query = new URLSearchParams({ sql: LOGS_SQL, iso_timestamp_start: new Date(from).toISOString(), iso_timestamp_end: new Date(to).toISOString() })
    try {
      const r = await http(`https://api.supabase.com/v1/projects/${ref}/analytics/endpoints/logs?${query}`,
        { headers: { Authorization: 'Bearer ' + env.logsToken, 'User-Agent': AGENT }, signal: AbortSignal.timeout(15000) })
      if (!r.ok) return { state: 'http_' + r.status, findings: null }
      const data = await r.json()
      if (data.error || !Array.isArray(data.result)) return { state: 'query_error', findings: null }
      return { state: 'ready', findings: appFindings(data.result as LogRow[], clock) }
    } catch { return { state: 'network_error', findings: null } }
  }

  async function deliver(to: string, incident: Incident) {
    const { subject, html, text } = mail(incident, label, clock)
    try {
      const r = await http('https://api.resend.com/emails', { method: 'POST', signal: AbortSignal.timeout(10000),
        headers: { Authorization: 'Bearer ' + env.resendKey, 'Content-Type': 'application/json', 'User-Agent': AGENT,
          // Une reprise après une réponse perdue n'envoie pas deux fois le même courriel.
          'Idempotency-Key': `bcr-incident/${new URL(env.base).hostname.split('.')[0]}/${incident.incident_id}/${incident.phase}` },
        body: JSON.stringify({ from: 'BCR Alertes <no-reply@bcrapp.ca>', to: [to], subject, html, text }) })
      return r.ok ? { sent: true, code: 'sent' } : { sent: false, code: 'resend_' + r.status }
    } catch { return { sent: false, code: 'resend_network' } }
  }

  return async function handle(req: Request): Promise<Response> {
    if (![env.staging, env.prod].includes(env.base) || !env.secret || !env.publishable) return send({ ok: false, code: 'configuration' }, 503)
    if (req.method !== 'POST') return send({ ok: false, code: 'invalid_input' }, 405)
    try {
      const pass = await rpc('bcr_monitor_begin_v1', {})
      if (!pass.go) return send({ ok: true, go: false })
      const [found, seen] = await Promise.all([Promise.all(probes(env).map(probe)), logs(pass.logs_from, pass.logs_to)])
      const open = found.filter(f => f !== null)
      // Un jeton expiré rendrait la surveillance aveugle sans bruit. Un échec réseau passager ne compte pas.
      if (/^http_(401|403)$/.test(seen.state)) open.push({ key: 'probe:logs', severity: 'warning',
        title: 'Les erreurs de l\'app ne sont plus lues', impact: 'Une erreur vue par un seul joueur ne sera pas signalée.',
        action: 'Le jeton de lecture des journaux a expiré ou a été retiré. Crée-en un nouveau et remplace le secret BCR_LOGS_TOKEN dans Supabase.',
        details: [['Réponse de Supabase', seen.state.replace('http_', 'code ')]] })
      const report = await rpc('bcr_monitor_report_v1', { p_probes: open, p_app: seen.findings, p_logs_state: seen.state,
        p_logs_until: seen.state === 'ready' ? pass.logs_to : null, p_mail_state: env.resendKey ? 'ready' : 'missing' })
      let sent = 0
      for (const incident of report.mails as Incident[]) {
        const result = await deliver(report.to, incident)
        if (result.sent) sent++
        await rpc('bcr_monitor_mail_v1', { p_incident: incident.incident_id, p_phase: incident.phase, p_sent: result.sent, p_code: result.code })
      }
      return send({ ok: true, go: true, probes: open.length, app: seen.findings?.length ?? null, logs: seen.state, mails: sent })
    } catch (e) {
      const reason = String((e as Error)?.message ?? '')
      console.error(JSON.stringify({ event: 'bcr.monitor.failed', reason: /^[a-z0-9_]+:[a-z0-9]+$/.test(reason) ? reason : 'error' }))
      return send({ ok: false, code: 'monitor_unavailable' }, 503)
    }
  }
}
