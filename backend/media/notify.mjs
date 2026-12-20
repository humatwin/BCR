import { connect as http2Connect, constants } from 'node:http2'
import { createPrivateKey, sign as cryptoSign } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { createClient } from '@supabase/supabase-js'

// Étape 14. Envoi des notifications réservées en base (bcr_notify_claim_v1).
// Push iPhone : directement chez Apple (APNs, HTTP/2, jeton JWT signé avec la clé .p8), sans Firebase.
// Courriel : aucun fournisseur choisi. Le pilote « log » construit le message, ne l'envoie pas et ferme
// l'envoi avec le code log_only. Les journaux ne contiennent jamais de jeton d'appareil ni d'adresse.

export const APNS = Object.freeze({
  hosts: { production: 'https://api.push.apple.com', sandbox: 'https://api.sandbox.push.apple.com' },
  jwtLifetimeMs: 50 * 60 * 1000,   // Apple refuse un jeton de plus d'une heure et en limite le renouvellement
  timeoutMs: 10_000,
  expirationSeconds: 24 * 3600     // Apple garde la notification un jour si l'iPhone est éteint
})

const deviceToken = /^[0-9a-f]{64,200}$/
const uuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/
const appleId = /^[A-Z0-9]{10}$/
const bundleId = /^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/
// Refus définitifs d'Apple : le jeton ne vaut plus rien pour cette app.
const invalidReasons = new Set(['BadDeviceToken', 'Unregistered', 'DeviceTokenNotForTopic'])

const b64url = value => Buffer.from(value).toString('base64url')

/**
 * Client APNs. Une connexion HTTP/2 par environnement, rouverte si elle tombe.
 * @param {{keyId:string, teamId:string, topic:string, key:string|import('node:crypto').KeyObject,
 *   hosts?:object, connect?:Function, now?:Function}} options
 */
export function createApnsClient({ keyId, teamId, topic, key, hosts = APNS.hosts, connect = http2Connect, now = Date.now }) {
  if (!appleId.test(keyId ?? '') || !appleId.test(teamId ?? '') || !bundleId.test(topic ?? ''))
    throw new Error('Configuration APNs invalide')
  const privateKey = typeof key === 'string' ? createPrivateKey(key) : key
  if (privateKey?.asymmetricKeyType !== 'ec') throw new Error('Clé APNs invalide')
  let cached = null
  const sessions = new Map()

  // Jeton du fournisseur : ES256, signature brute (r||s) comme l'exige JWT.
  function providerToken() {
    const at = now()
    if (cached && at - cached.at < APNS.jwtLifetimeMs) return cached.value
    const header = b64url(JSON.stringify({ alg: 'ES256', kid: keyId }))
    const claims = b64url(JSON.stringify({ iss: teamId, iat: Math.floor(at / 1000) }))
    const signature = cryptoSign('sha256', Buffer.from(`${header}.${claims}`), { key: privateKey, dsaEncoding: 'ieee-p1363' })
    cached = { at, value: `${header}.${claims}.${b64url(signature)}` }
    return cached.value
  }

  function session(environment) {
    let current = sessions.get(environment)
    if (!current || current.closed || current.destroyed) {
      current = connect(hosts[environment])
      current.on('error', () => sessions.delete(environment))
      current.on('close', () => sessions.delete(environment))
      sessions.set(environment, current)
    }
    return current
  }

  /** @returns {Promise<{status:number, reason?:string}>} status 0 : réseau indisponible. */
  function send({ token, environment }, { title, body, badge, category, notification_id: id }) {
    return new Promise(done => {
      let request
      try {
        request = session(environment).request({
          [constants.HTTP2_HEADER_METHOD]: 'POST',
          [constants.HTTP2_HEADER_PATH]: `/3/device/${token}`,
          authorization: `bearer ${providerToken()}`,
          'apns-topic': topic,
          'apns-push-type': 'alert',
          'apns-priority': '10',
          'apns-expiration': String(Math.floor(now() / 1000) + APNS.expirationSeconds),
          'apns-collapse-id': id,
          'content-type': 'application/json'
        })
      } catch { return done({ status: 0 }) }
      const timer = setTimeout(() => request.close(constants.NGHTTP2_CANCEL), APNS.timeoutMs)
      let status = 0, text = ''
      request.on('response', headers => { status = Number(headers[constants.HTTP2_HEADER_STATUS]) })
      request.on('data', chunk => { if (text.length < 2048) text += chunk })
      request.on('error', () => {})
      request.on('close', () => {
        clearTimeout(timer)
        let reason
        try { reason = text ? JSON.parse(text).reason : undefined } catch {}
        done({ status, reason })
      })
      // Aucune donnée personnelle : texte générique, identifiant de notification et catégorie.
      request.end(JSON.stringify({
        aps: { alert: { title, body }, badge, sound: 'default', 'thread-id': category },
        bcr: { notification_id: id, category }
      }))
    })
  }

  function close() { for (const s of sessions.values()) s.close(); sessions.clear() }
  return { send, close, providerToken }
}

/** Message texte d'un courriel, avec le lien de désabonnement exigé par la loi canadienne anti-pourriel. */
export function buildEmail(item, unsubscribeUrl) {
  const url = new URL(unsubscribeUrl)
  url.searchParams.set('token', item.unsubscribe_token)
  url.searchParams.set('category', item.category)
  const en = item.locale === 'en'
  const text = [item.body, '',
    en ? 'Open the BCR app to see the details.' : 'Ouvre l’app BCR pour voir le détail.', '',
    en ? `Stop these emails: ${url}` : `Ne plus recevoir ces courriels : ${url}`].join('\n')
  return { to: item.email, subject: `BCR · ${item.title}`, text,
    headers: { 'List-Unsubscribe': `<${url}>`, 'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click' } }
}

// Pilote « journal seulement » : rien ne part, l'adresse n'est jamais écrite.
export const logMailer = { name: 'log', async send() { return { outcome: 'skipped', code: 'log_only' } } }

function checkItem(item) {
  if (!Number.isSafeInteger(item?.id) || !uuid.test(item.notification_id ?? '') || typeof item.title !== 'string'
      || typeof item.body !== 'string' || !['photo', 'highlight', 'rating', 'account'].includes(item.category))
    throw new Error('Envoi inattendu')
  if (item.channel === 'push') {
    if (!Array.isArray(item.devices) || item.devices.length === 0 || item.devices.some(d =>
      !deviceToken.test(d?.token ?? '') || !['production', 'sandbox'].includes(d.environment))) throw new Error('Envoi inattendu')
  } else if (item.channel === 'email') {
    if (typeof item.email !== 'string' || !item.email.includes('@') || !uuid.test(item.unsubscribe_token ?? ''))
      throw new Error('Envoi inattendu')
  } else throw new Error('Envoi inattendu')
}

/**
 * Service d'envoi (`node server.mjs notify`). Chaque appel traite un lot puis s'arrête : aucune planification.
 * Variables : BCR_SUPABASE_URL, BCR_STORAGE_SECRET (clé secrète du serveur), puis pour le push
 * BCR_APNS_KEY_ID, BCR_APNS_TEAM_ID, BCR_APNS_TOPIC, BCR_APNS_KEY_FILE ; pour le courriel
 * BCR_EMAIL_DRIVER=log et BCR_UNSUBSCRIBE_URL (https).
 */
export function createNotifyWorker({ env = process.env, admin = null, apns = undefined, mailer = undefined,
  transport = fetch, log = () => {} } = {}) {
  if (apns === undefined && env.BCR_APNS_KEY_FILE) {
    apns = createApnsClient({ keyId: env.BCR_APNS_KEY_ID, teamId: env.BCR_APNS_TEAM_ID, topic: env.BCR_APNS_TOPIC,
      key: readFileSync(env.BCR_APNS_KEY_FILE, 'utf8') })
  }
  if (mailer === undefined && env.BCR_EMAIL_DRIVER) {
    if (env.BCR_EMAIL_DRIVER !== 'log') throw new Error('Pilote de courriel inconnu')
    mailer = logMailer
  }
  let unsubscribeUrl = null
  if (mailer) {
    unsubscribeUrl = env.BCR_UNSUBSCRIBE_URL
    if (!unsubscribeUrl || new URL(unsubscribeUrl).protocol !== 'https:') throw new Error('BCR_UNSUBSCRIBE_URL requis (https)')
  }
  const channels = [apns && 'push', mailer && 'email'].filter(Boolean)
  if (!admin) {
    const { BCR_SUPABASE_URL: url, BCR_STORAGE_SECRET: secret } = env
    if (!url || !secret?.startsWith('sb_secret_') || new URL(url).protocol !== 'https:' || new URL(url).origin !== url)
      throw new Error('Configuration serveur requise')
    admin = createClient(url, secret, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
      global: { fetch: transport } })
  }

  async function report(item, outcome, code, invalid) {
    const args = { p_delivery: item.id, p_outcome: outcome, p_code: code ?? null }
    if (invalid?.length) args.p_invalid_tokens = invalid
    const { data, error } = await admin.rpc('bcr_notify_result_v1', args)
    // Si le résultat n'est pas enregistré, l'envoi sera repris après 15 minutes.
    if (error || data?.ok !== true) throw new Error('Résultat non enregistré')
    log({ event: 'bcr.notify.delivery', channel: item.channel, category: item.category, state: data.state, code: code ?? null,
      devices_disabled: data.devices_disabled ?? 0 })
    return data.state
  }

  async function push(item) {
    const answers = await Promise.all(item.devices.map(device => apns.send(device, item)))
    const invalid = item.devices.filter((d, i) => answers[i].status === 410 ||
      (answers[i].status === 400 && invalidReasons.has(answers[i].reason))).map(d => d.token)
    if (answers.some(a => a.status === 200)) return report(item, 'sent', null, invalid)
    if (invalid.length === item.devices.length) return report(item, 'failed', 'invalid_token', invalid)
    // 403 : clé ou équipe refusée (configuration), 429 et 5xx : Apple surchargé, 0 : réseau.
    const auth = answers.some(a => a.status === 403)
    const malformed = answers.every(a => a.status === 400 || a.status === 413)
    if (malformed) return report(item, 'failed', 'apns_rejected', invalid)
    return report(item, 'retry', auth ? 'apns_auth' : 'apns_unavailable', invalid)
  }

  async function email(item) {
    const answer = await mailer.send(buildEmail(item, unsubscribeUrl))
    return report(item, answer.outcome, answer.code)
  }

  async function run(limit = 50) {
    if (channels.length === 0) throw new Error('Aucun canal configuré')
    const { data, error } = await admin.rpc('bcr_notify_claim_v1', { p_channels: channels, p_limit: limit })
    if (error || data?.ok !== true || !Array.isArray(data.items)) throw new Error('File indisponible')
    const outcome = { claimed: data.items.length, closed: data.skipped ?? 0, sent: 0, queued: 0, failed: 0, skipped: 0, errors: 0 }
    for (const item of data.items) {
      try {
        checkItem(item)
        const state = item.channel === 'push' ? await push(item) : await email(item)
        outcome[state] = (outcome[state] ?? 0) + 1
      } catch {
        outcome.errors++
        log({ event: 'bcr.notify.delivery', channel: item?.channel ?? null, ok: false, code: 'worker_error' })
      }
    }
    return outcome
  }

  async function cleanup() {
    const { data, error } = await admin.rpc('bcr_notifications_cleanup_v1', {})
    if (error || data?.ok !== true) throw new Error('Purge indisponible')
    return data
  }

  return { run, cleanup, channels, close: () => apns?.close?.() }
}
