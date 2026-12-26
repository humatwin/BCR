// node --experimental-strip-types --test supabase/functions/bcr-monitor/handler.test.ts
// Supabase, Resend et le site sont simulés : aucun appel réseau, aucune clé réelle.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createHandler, type Env } from './handler.ts'
import { appFindings, type LogRow } from './logs.ts'
import { duration, mail, type Incident } from './mail.ts'

const staging = 'https://tfhofsevbgrdeypryuqk.supabase.co', prod = 'https://lzqcugneykyvfzttbjdm.supabase.co'
const env: Env = { base: prod, secret: 'sb_secret_x', publishable: 'sb_publishable_x', resendKey: 're_x', logsToken: 'sbp_x', staging, prod }
const clock = (d: Date) => d.toISOString()
const incident = (over: Partial<Incident> = {}): Incident => ({ incident_id: 7, phase: 'open', scope: 'base', severity: 'critical',
  title: 'La tâche bcr-stats a échoué', impact: 'Cotes figées.', action: 'Transmets.', details: [['Message d\'erreur', '<b>x</b> & "y"']],
  occurrences: 1, opened_at: '2026-12-26T15:00:00Z', closed_at: null, ...over })
const rows: LogRow[] = [
  { timestamp: '2026-12-25T20:31:37.968000', source: 'postgres_logs', message: 'canceling statement due to statement timeout', status: '', proxy: '', ms: '',
    sqlstate: '57014', context: 'PL/pgSQL function bcr_app.ranking_member(text,text) line 5\nPL/pgSQL function public.bcr_rankings_v1(text) line 17' },
  { timestamp: '2026-12-25T20:31:34.830000', source: 'edge_logs', message: 'POST | 500 | https://x.supabase.co/rest/v1/rpc/bcr_rankings_v1 | BCR/20261224 CFNetwork/3860',
    status: '500', proxy: 'PostgREST; error=57014', ms: '3234', sqlstate: '', context: '' }]

type Reply = { status?: number, body?: unknown, fail?: boolean }
function fixture(over: { go?: boolean, mails?: Incident[], reply?: (url: string, n: number) => Reply | undefined, env?: Partial<Env> } = {}) {
  const calls: { url: string, init: any }[] = [], count = new Map<string, number>()
  const http = async (input: any, init: any) => {
    const url = String(input), path = url.split('?')[0]
    calls.push({ url, init }); count.set(path, (count.get(path) ?? 0) + 1)
    const custom = over.reply?.(path, count.get(path)!)
    if (custom?.fail) throw new TypeError('réseau')
    if (custom) return new Response(typeof custom.body === 'string' ? custom.body : JSON.stringify(custom.body ?? {}), { status: custom.status ?? 200 })
    if (url.endsWith('begin_v1')) return Response.json({ ok: true, go: over.go ?? true, logs_from: '2026-12-26T15:00:00+00:00', logs_to: '2026-12-26T15:05:00+00:00' })
    if (url.endsWith('report_v1')) return Response.json({ ok: true, to: 'a@example.invalid', mails: over.mails ?? [] })
    if (url.includes('/analytics/')) return Response.json({ result: [] })
    return Response.json({ ok: true, id: 'x' })
  }
  const run = () => createHandler({ ...env, ...over.env }, http as typeof fetch, async () => {})(new Request('https://x/', { method: 'POST' }))
  const sent = (name: string) => calls.filter(c => c.url.endsWith(name)).map(c => JSON.parse(c.init.body))
  return { run, calls, sent }
}

test('tout va bien : cinq essais, aucun courriel, clé secrète jamais envoyée hors de la base', async () => {
  const f = fixture()
  assert.deepEqual(await (await f.run()).json(), { ok: true, go: true, probes: 0, app: 0, logs: 'ready', mails: 0 })
  assert.deepEqual(f.sent('report_v1')[0].p_probes, [])
  for (const c of f.calls) if (new Headers(c.init.headers).get('apikey') === env.secret) assert.match(c.url, /\/rpc\/bcr_monitor_/)
  assert.equal(f.calls.find(c => c.url.startsWith('https://bcrapp.ca'))!.init.headers.apikey, undefined)
})
test('passage déjà fait : rien d\'autre n\'est appelé', async () => {
  const f = fixture({ go: false }); assert.equal((await (await f.run()).json()).go, false); assert.equal(f.calls.length, 1)
})
test('échec confirmé par un deuxième essai : panne avec tous les détails', async () => {
  const f = fixture({ reply: u => u.endsWith('bcr_rankings_v1') ? { status: 500, body: { code: '57014', message: 'timeout' } } : undefined })
  await f.run(); const [p] = f.sent('report_v1')[0].p_probes
  assert.equal(p.key, 'probe:rankings'); assert.equal(p.severity, 'critical')
  assert.match(JSON.stringify(p.details), /57014/); assert.match(JSON.stringify(p.details), /code 500/)
})
test('échec isolé, réponse ok:false et réseau coupé', async () => {
  const once = fixture({ reply: (u, n) => u.endsWith('bcr_rankings_v1') && n === 1 ? { status: 500 } : undefined })
  await once.run(); assert.deepEqual(once.sent('report_v1')[0].p_probes, [])
  const refused = fixture({ reply: u => u.endsWith('bcr_find_profiles_v1') ? { body: { ok: false } } : undefined })
  await refused.run(); assert.equal(refused.sent('report_v1')[0].p_probes[0].key, 'probe:search')
  const site = fixture({ reply: u => u.startsWith('https://bcrapp.ca') ? { fail: true } : undefined })
  await site.run(); assert.equal(site.sent('report_v1')[0].p_probes[0].key, 'probe:site')
})
test('staging : le site n\'est pas essayé', async () => {
  const f = fixture({ env: { base: staging } }); await f.run()
  assert.equal(f.calls.some(c => c.url.startsWith('https://bcrapp.ca')), false)
})
test('journaux : jeton absent, refusé, en panne', async () => {
  const none = fixture({ env: { logsToken: '' } }); await none.run()
  assert.equal(none.sent('report_v1')[0].p_app, null); assert.equal(none.sent('report_v1')[0].p_logs_state, 'missing')
  const expired = fixture({ reply: u => u.includes('/analytics/') ? { status: 401 } : undefined }); await expired.run()
  const r = expired.sent('report_v1')[0]
  assert.equal(r.p_app, null); assert.equal(r.p_logs_until, null); assert.equal(r.p_probes[0].key, 'probe:logs')
  const down = fixture({ reply: u => u.includes('/analytics/') ? { status: 500 } : undefined }); await down.run()
  assert.deepEqual(down.sent('report_v1')[0].p_probes, [])
})
test('une vraie erreur du 25 décembre : fonction, code, version de l\'app et endroit du code', () => {
  const [f] = appFindings(rows, clock); const d = Object.fromEntries(f.details)
  assert.equal(f.key, 'app:/rest/v1/rpc/bcr_rankings_v1'); assert.equal(f.severity, 'warning')
  assert.equal(f.title, 'Erreur dans l\'app : les classements')
  assert.match(d['Code'], /500 \(57014 : la base a mis trop de temps/); assert.match(d['Utilisé depuis'], /20261224/)
  assert.match(d['Endroit exact dans le code'], /ranking_member/); assert.deepEqual(f.events, ['2026-12-25T20:31:34.830Z'])
})
test('journaux : erreur de base sans requête ignorée, doublon des fonctions Edge et 429', () => {
  assert.deepEqual(appFindings([rows[0]], clock), [])
  const row = (source: string, message: string, status: string): LogRow => ({ ...rows[1], source, message, status, proxy: '' })
  const found = appFindings([row('edge_logs', 'POST | 503 | https://x.supabase.co/functions/v1/bcr-web/a | Mozilla', '503'),
    row('function_edge_logs', 'POST | 503 | https://x.supabase.co/functions/v1/bcr-web/a', '503'),
    row('edge_logs', 'POST | 429 | https://x.supabase.co/auth/v1/signup | BCR/20261224', '429')], clock)
  assert.deepEqual(found.map(f => [f.key, f.events!.length, f.severity]),
    [['app:/functions/v1/bcr-web/a', 1, 'warning'], ['app:/auth/v1/signup', 1, 'critical']])
})
test('courriel envoyé, noté, sans doublon possible', async () => {
  const f = fixture({ mails: [incident()] }); assert.equal((await (await f.run()).json()).mails, 1)
  const c = f.calls.find(c => c.url === 'https://api.resend.com/emails')!, body = JSON.parse(c.init.body)
  assert.deepEqual(body.to, ['a@example.invalid']); assert.equal(c.init.headers['Idempotency-Key'], 'bcr-incident/lzqcugneykyvfzttbjdm/7/open')
  assert.deepEqual(f.sent('monitor_mail_v1'), [{ p_incident: 7, p_phase: 'open', p_sent: true, p_code: 'sent' }])
})
test('Resend refuse ou se tait : le courriel reste à envoyer', async () => {
  for (const [reply, code] of [[{ status: 429 }, 'resend_429'], [{ fail: true }, 'resend_network']] as [Reply, string][]) {
    const f = fixture({ mails: [incident()], reply: u => u.includes('resend') ? reply : undefined }); await f.run()
    assert.deepEqual(f.sent('monitor_mail_v1'), [{ p_incident: 7, p_phase: 'open', p_sent: false, p_code: code }])
  }
})
test('contenu du courriel : échappé, complet, réglé', () => {
  const open = mail(incident(), '', clock)
  assert.equal(open.subject, 'Panne importante BCR : La tâche bcr-stats a échoué')
  assert.ok(!open.html.includes('<b>x</b>')); assert.match(open.text, /<b>x<\/b> & "y"/); assert.match(open.html, /workers\.dev\/pannes/)
  const done = mail(incident({ phase: 'close', closed_at: '2026-12-26T16:35:00Z' }), '[STAGING] ', clock)
  assert.match(done.subject, /^\[STAGING\] Panne réglée BCR/); assert.match(done.text, /Durée : 1 h 35/); assert.doesNotMatch(done.text, /Quoi faire/)
  assert.equal(duration('2026-12-20T00:00:00Z', '2026-12-26T00:00:00Z'), '6 jours')
})
test('mauvais projet, mauvaise méthode, base muette', async () => {
  const f = fixture({ env: { base: 'https://autre.supabase.co' } }); assert.equal((await f.run()).status, 503); assert.equal(f.calls.length, 0)
  assert.equal((await createHandler(env, fetch)(new Request('https://x/'))).status, 405)
  assert.equal((await fixture({ reply: u => u.endsWith('begin_v1') ? { status: 500 } : undefined }).run()).status, 503)
})
