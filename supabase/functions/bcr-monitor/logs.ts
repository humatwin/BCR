// Erreurs de l'app dans les journaux Supabase (dialecte ClickHouse). Jamais l'adresse IP, la ville ni le compte.
import type { Finding } from './handler.ts'

export type LogRow = { timestamp: string, source: string, message: string, status: string, proxy: string, ms: string,
  sqlstate: string, context: string }

export const LOGS_SQL = `select timestamp, source, event_message as message,
 log_attributes['response.status_code'] as status, log_attributes['response.headers.proxy_status'] as proxy,
 log_attributes['response.origin_time'] as ms, log_attributes['parsed.sql_state_code'] as sqlstate,
 substring(log_attributes['parsed.context'],1,1500) as context
from logs
where (source in ('edge_logs','function_edge_logs') and event_message not ilike '%BCR-monitor%'
  and (toInt32OrZero(log_attributes['response.status_code']) between 500 and 599
   or (log_attributes['response.status_code']='429' and event_message ilike '%/auth/v1/%')))
 or (source='postgres_logs' and log_attributes['parsed.error_severity'] in ('ERROR','FATAL','PANIC')
  and log_attributes['parsed.application_name'] ilike 'PostgREST%')
order by timestamp desc limit 200`

// « Aucun fuseau » dans la réponse : les journaux sont en UTC.
const utc = (t: string) => new Date(/[zZ]|[+-]\d\d:?\d\d$/.test(t) ? t : t.replace(' ', 'T') + 'Z')

const NAMES: [RegExp, string][] = [
  [/bcr_rankings|bcr_ranking_/, 'les classements'], [/bcr_profile|bcr_player|bcr_elite|bcr_avatars/, 'une fiche de joueur'],
  [/bcr_find_profiles/, 'la recherche de joueurs'], [/bcr_claim_profile/, 'l\'association d\'une fiche'],
  [/bcr_event|bcr_find_events|bcr_home_events/, 'les tournois'], [/bcr_head_to_head/, 'le face-à-face'],
  [/bcr_journal/, 'le Journal BCR'], [/bcr_highlight|bcr_video/, 'les moments forts'], [/bcr_live/, 'le live'],
  [/bcr_announcement|bcr_home/, 'l\'accueil'], [/bcr-stripe/, 'les paiements'], [/bcr-web|bcr-handoff/, 'le site BCR Photos'],
  [/bcr_media|bcr-media|\/storage\//, 'les photos'], [/\/auth\/v1\/(signup|resend|verify|otp)/, 'l\'inscription'],
  [/\/auth\/v1\/recover/, 'le mot de passe oublié'], [/\/auth\/v1\//, 'la connexion'], [/bcr_admin/, 'le site admin']]
const CODES: Record<string, string> = { '57014': 'la base a mis trop de temps à répondre', '53300': 'trop de connexions à la base',
  '40P01': 'deux opérations se sont bloquées', '25006': 'la base est en lecture seule', '53100': 'le disque de la base est plein' }

export function appFindings(rows: LogRow[], clock: (d: Date) => string): Finding[] {
  const groups = new Map<string, { at: Date, status: string, code: string, ms: number, app: string }[]>()
  const database = rows.filter(r => r.source === 'postgres_logs')
  for (const r of rows) {
    if (r.source === 'postgres_logs') continue
    // « POST | 500 | https://…/rest/v1/rpc/bcr_rankings_v1 | BCR/20261224 CFNetwork/… »
    const [, , address = '', agent = ''] = r.message.split(' | ')
    let path: string
    try { path = new URL(address).pathname } catch { continue }
    if (r.source === 'edge_logs' && path.startsWith('/functions/')) continue // déjà dans function_edge_logs
    // Un identifiant dans le chemin ne crée pas une panne par élément.
    path = path.replace(/[0-9a-f]{8}-[0-9a-f-]{27}/gi, '…').slice(0, 120)
    const app = /^BCR\/(\d+)/.exec(agent)?.[1]
    const list = groups.get(path) ?? groups.set(path, []).get(path)!
    list.push({ at: utc(r.timestamp), status: r.status, code: /error=(\w+)/.exec(r.proxy ?? '')?.[1] ?? '', ms: Number(r.ms) || 0,
      app: app ? 'app iPhone, version ' + app : 'autre (site ou navigateur)' })
  }
  return [...groups].slice(0, 50).map(([path, list]) => {
    list.sort((a, b) => a.at.getTime() - b.at.getTime())
    const last = list[list.length - 1], first = list[0]
    const name = NAMES.find(([re]) => re.test(path))?.[1] ?? 'une fonction du serveur'
    const fn = path.split('/').pop() ?? ''
    // L'erreur de la base est écrite à la fin de la requête, à quelques secondes de la ligne HTTP.
    const near = database.find(d => list.some(l => Math.abs(utc(d.timestamp).getTime() - l.at.getTime()) < 15000)
      && (fn.startsWith('bcr_') ? (d.context ?? '').includes(fn) || !/bcr_\w+_v\d/.test(d.context ?? '') : false))
    const code = last.code || near?.sqlstate || '', limited = last.status === '429'
    const details: [string, string][] = [
      ['Heure de la dernière erreur', clock(last.at)], ['Erreurs dans ce relevé', String(list.length)],
      ['Fonction', path], ['Code', last.status + (code ? ` (${code}${CODES[code] ? ' : ' + CODES[code] : ''})` : '')],
      ['Durée', last.ms ? (last.ms / 1000).toFixed(1).replace('.', ',') + ' s' : 'inconnue'],
      ['Utilisé depuis', [...new Set(list.map(l => l.app))].join(' ; ')]]
    if (near) details.push(['Message de la base', near.message.slice(0, 400)])
    if (near?.context) details.push(['Endroit exact dans le code', near.context])
    return { key: 'app:' + path, severity: limited || list.length >= 3 ? 'critical' : 'warning',
      title: limited ? `Trop de demandes : ${name}` : `Erreur dans l'app : ${name}`,
      impact: limited ? 'Des personnes sont refusées pour l\'instant, par exemple parce que la limite de courriels est atteinte.'
        : `Au moins une personne a vu une erreur en ouvrant ${name}. Réessayer suffit souvent.`,
      action: limited ? 'Vérifie les limites d\'envoi dans Supabase et Resend.'
        : 'Une erreur isolée peut attendre. Si elle se répète, transmets ce message à Claude.',
      details, first_event_at: first.at.toISOString(), last_event_at: last.at.toISOString(), events: list.map(l => l.at.toISOString()) }
  })
}
