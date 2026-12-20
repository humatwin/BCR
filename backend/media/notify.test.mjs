import test from 'node:test'
import assert from 'node:assert/strict'
import { createServer, connect } from 'node:http2'
import { generateKeyPairSync, verify } from 'node:crypto'
import { mkdtemp, writeFile, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { createApnsClient, createNotifyWorker, buildEmail, logMailer, APNS } from './notify.mjs'

// Aucun appel réseau externe : un faux serveur Apple local (HTTP/2 sans TLS) et une base simulée.
const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' })
const pem = privateKey.export({ type: 'pkcs8', format: 'pem' })
const tokenA = 'a'.repeat(64), tokenB = 'b'.repeat(64)
const nid = '11111111-2222-4333-8444-555555555555'
const unsub = '99999999-8888-4777-8666-555555555555'
const apple = { keyId: 'ABC123DEFG', teamId: 'TEAM123456', topic: 'ca.bcr.app' }

function pushItem(extra = {}) {
  return { id: 7, channel: 'push', notification_id: nid, category: 'photo', locale: 'fr', attempt: 1,
    title: 'Nouvelle photo', body: 'Une nouvelle photo de toi a été publiée.', badge: 2,
    devices: [{ token: tokenA, environment: 'sandbox' }], ...extra }
}
function emailItem(extra = {}) {
  return { id: 8, channel: 'email', notification_id: nid, category: 'rating', locale: 'fr', attempt: 1,
    title: 'Ta cote BCR a changé', body: 'Simple 1550 (+18)', badge: 1, email: 'joueur@example.invalid',
    unsubscribe_token: unsub, ...extra }
}
function fakeAdmin(items, results = {}) {
  const calls = []
  return { calls, rpc: async (name, args) => {
    calls.push([name, args])
    if (name === 'bcr_notify_claim_v1') return { data: { ok: true, items, skipped: 0 }, error: null }
    if (name === 'bcr_notify_result_v1') {
      const state = results.state ?? (args.p_outcome === 'retry' ? 'queued' : args.p_outcome)
      return { data: { ok: true, state, devices_disabled: args.p_invalid_tokens?.length ?? 0 }, error: null }
    }
    if (name === 'bcr_notifications_cleanup_v1') return { data: { ok: true, notifications: 3 }, error: null }
    return { data: null, error: { message: 'inconnu' } }
  } }
}
const fakeApns = answers => ({ sent: [], async send(device, item) { this.sent.push([device, item]); return answers[device.token] ?? { status: 200 } } })

test('jeton du fournisseur : ES256 vérifiable, réutilisé 50 minutes puis renouvelé', () => {
  let clock = Date.UTC(2026, 11, 16, 12)
  const client = createApnsClient({ ...apple, key: pem, now: () => clock })
  const first = client.providerToken()
  const [h, c, s] = first.split('.')
  assert.deepEqual(JSON.parse(Buffer.from(h, 'base64url')), { alg: 'ES256', kid: apple.keyId })
  assert.deepEqual(JSON.parse(Buffer.from(c, 'base64url')), { iss: apple.teamId, iat: clock / 1000 })
  assert.ok(verify('sha256', Buffer.from(`${h}.${c}`), { key: publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(s, 'base64url')))
  clock += APNS.jwtLifetimeMs - 1
  assert.equal(client.providerToken(), first)
  clock += 2
  assert.notEqual(client.providerToken(), first)
})

test('configuration APNs refusée : identifiants, sujet ou clé invalides', () => {
  assert.throws(() => createApnsClient({ ...apple, keyId: 'court', key: pem }), /Configuration APNs/)
  assert.throws(() => createApnsClient({ ...apple, topic: 'sans-point', key: pem }), /Configuration APNs/)
  const { privateKey: rsa } = generateKeyPairSync('rsa', { modulusLength: 1024 })
  assert.throws(() => createApnsClient({ ...apple, key: rsa }), /Clé APNs/)
})

test('requête APNs : chemin, en-têtes, contenu sans donnée personnelle, réponses d’Apple', async () => {
  const seen = []
  const server = createServer()
  server.on('stream', (stream, headers) => {
    let body = ''
    stream.on('data', c => { body += c })
    stream.on('end', () => {
      seen.push({ headers, body: JSON.parse(body) })
      const token = headers[':path'].split('/').pop()
      if (token === tokenB) { stream.respond({ ':status': 410 }); stream.end(JSON.stringify({ reason: 'Unregistered' })) }
      else { stream.respond({ ':status': 200, 'apns-id': 'x' }); stream.end() }
    })
  })
  await new Promise(r => server.listen(0, '127.0.0.1', r))
  const origin = `http://127.0.0.1:${server.address().port}`
  const client = createApnsClient({ ...apple, key: pem, hosts: { sandbox: origin, production: origin } })
  try {
    const ok = await client.send({ token: tokenA, environment: 'sandbox' }, pushItem())
    const gone = await client.send({ token: tokenB, environment: 'production' }, pushItem())
    assert.deepEqual(ok, { status: 200, reason: undefined })
    assert.deepEqual(gone, { status: 410, reason: 'Unregistered' })
    const { headers, body } = seen[0]
    assert.equal(headers[':method'], 'POST')
    assert.equal(headers[':path'], `/3/device/${tokenA}`)
    assert.equal(headers['apns-topic'], 'ca.bcr.app')
    assert.equal(headers['apns-push-type'], 'alert')
    assert.equal(headers['apns-collapse-id'], nid)
    assert.match(headers.authorization, /^bearer [\w-]+\.[\w-]+\.[\w-]+$/)
    assert.deepEqual(body, { aps: { alert: { title: 'Nouvelle photo', body: 'Une nouvelle photo de toi a été publiée.' },
      badge: 2, sound: 'default', 'thread-id': 'photo' }, bcr: { notification_id: nid, category: 'photo' } })
  } finally { client.close(); server.close() }
})

test('serveur Apple injoignable : statut 0, sans exception', async () => {
  const client = createApnsClient({ ...apple, key: pem, hosts: { sandbox: 'http://127.0.0.1:1', production: 'http://127.0.0.1:1' } })
  assert.equal((await client.send({ token: tokenA, environment: 'sandbox' }, pushItem())).status, 0)
  client.close()
})

test('push envoyé : un appareil accepté suffit, les jetons refusés sont désactivés', async () => {
  const logs = []
  const admin = fakeAdmin([pushItem({ devices: [{ token: tokenA, environment: 'sandbox' }, { token: tokenB, environment: 'production' }] })])
  const apns = fakeApns({ [tokenB]: { status: 410, reason: 'Unregistered' } })
  const worker = createNotifyWorker({ env: {}, admin, apns, log: e => logs.push(e) })
  assert.deepEqual(worker.channels, ['push'])
  assert.deepEqual(await worker.run(), { claimed: 1, closed: 0, sent: 1, queued: 0, failed: 0, skipped: 0, errors: 0 })
  assert.deepEqual(admin.calls[0], ['bcr_notify_claim_v1', { p_channels: ['push'], p_limit: 50 }])
  assert.deepEqual(admin.calls[1], ['bcr_notify_result_v1', { p_delivery: 7, p_outcome: 'sent', p_code: null, p_invalid_tokens: [tokenB] }])
  assert.equal(apns.sent.length, 2)
  assert.ok(!JSON.stringify(logs).includes(tokenA) && !JSON.stringify(logs).includes(tokenB), 'aucun jeton dans les journaux')
})

test('push : tous les jetons refusés, Apple indisponible, clé refusée, requête rejetée', async () => {
  const cases = [
    [{ [tokenA]: { status: 400, reason: 'BadDeviceToken' } }, 'failed', 'invalid_token', [tokenA]],
    [{ [tokenA]: { status: 503 } }, 'retry', 'apns_unavailable', undefined],
    [{ [tokenA]: { status: 0 } }, 'retry', 'apns_unavailable', undefined],
    [{ [tokenA]: { status: 429, reason: 'TooManyRequests' } }, 'retry', 'apns_unavailable', undefined],
    [{ [tokenA]: { status: 403, reason: 'InvalidProviderToken' } }, 'retry', 'apns_auth', undefined],
    [{ [tokenA]: { status: 400, reason: 'PayloadTooLarge' } }, 'failed', 'apns_rejected', undefined]
  ]
  for (const [answers, outcome, code, invalid] of cases) {
    const admin = fakeAdmin([pushItem()])
    await createNotifyWorker({ env: {}, admin, apns: fakeApns(answers) }).run()
    const args = admin.calls[1][1]
    assert.equal(args.p_outcome, outcome, JSON.stringify(answers))
    assert.equal(args.p_code, code)
    assert.deepEqual(args.p_invalid_tokens, invalid)
  }
})

test('courriel : message bilingue, lien de désabonnement, pilote journal sans envoi ni adresse', async () => {
  const message = buildEmail(emailItem(), 'https://bcr.example/desabonnement')
  assert.equal(message.to, 'joueur@example.invalid')
  assert.equal(message.subject, 'BCR · Ta cote BCR a changé')
  assert.match(message.text, /^Simple 1550 \(\+18\)\n\nOuvre l’app BCR/)
  assert.ok(message.text.includes(`https://bcr.example/desabonnement?token=${unsub}&category=rating`))
  assert.equal(message.headers['List-Unsubscribe'], `<https://bcr.example/desabonnement?token=${unsub}&category=rating>`)
  assert.match(buildEmail(emailItem({ locale: 'en' }), 'https://bcr.example/u').text, /Open the BCR app[\s\S]*Stop these emails/)
  const logs = []
  const admin = fakeAdmin([emailItem()])
  const worker = createNotifyWorker({ env: { BCR_EMAIL_DRIVER: 'log', BCR_UNSUBSCRIBE_URL: 'https://bcr.example/u' }, admin,
    apns: null, log: e => logs.push(e) })
  assert.deepEqual(worker.channels, ['email'])
  assert.equal((await worker.run()).skipped, 1)
  assert.deepEqual(admin.calls[1][1], { p_delivery: 8, p_outcome: 'skipped', p_code: 'log_only' })
  assert.ok(!JSON.stringify(logs).includes('@'), 'aucune adresse dans les journaux')
  assert.equal(logMailer.name, 'log')
})

test('envoi inattendu ou résultat non enregistré : compté en erreur, les autres continuent', async () => {
  const admin = fakeAdmin([pushItem({ devices: [{ token: 'pas-hex', environment: 'sandbox' }] }), pushItem({ id: 9, channel: 'sms' }),
    pushItem({ id: 10 })])
  const outcome = await createNotifyWorker({ env: {}, admin, apns: fakeApns({}) }).run(3)
  assert.equal(outcome.errors, 2)
  assert.equal(outcome.sent, 1)
  const broken = { rpc: async name => name === 'bcr_notify_claim_v1'
    ? { data: { ok: true, items: [pushItem()] }, error: null } : { data: null, error: { message: 'x' } } }
  assert.equal((await createNotifyWorker({ env: {}, admin: broken, apns: fakeApns({}) }).run()).errors, 1)
  const down = { rpc: async () => ({ data: null, error: { message: 'x' } }) }
  await assert.rejects(createNotifyWorker({ env: {}, admin: down, apns: fakeApns({}) }).run(), /File indisponible/)
})

test('configuration du service : canaux, adresse de désabonnement, clé .p8 lue depuis un fichier', async () => {
  const admin = fakeAdmin([])
  await assert.rejects(createNotifyWorker({ env: {}, admin, apns: null, mailer: null }).run(), /Aucun canal/)
  assert.deepEqual(await createNotifyWorker({ env: {}, admin, apns: null, mailer: null }).cleanup(), { ok: true, notifications: 3 })
  assert.throws(() => createNotifyWorker({ env: { BCR_EMAIL_DRIVER: 'smtp' }, admin }), /Pilote de courriel/)
  assert.throws(() => createNotifyWorker({ env: { BCR_EMAIL_DRIVER: 'log', BCR_UNSUBSCRIBE_URL: 'http://bcr.example/u' }, admin }), /https/)
  assert.throws(() => createNotifyWorker({ env: { BCR_EMAIL_DRIVER: 'log', BCR_UNSUBSCRIBE_URL: 'https://bcr.example/u' } }), /Configuration serveur/)
  const dir = await mkdtemp(join(tmpdir(), 'bcr-apns-'))
  try {
    await writeFile(join(dir, 'AuthKey.p8'), pem, { mode: 0o600 })
    const worker = createNotifyWorker({ env: { BCR_APNS_KEY_FILE: join(dir, 'AuthKey.p8'), BCR_APNS_KEY_ID: apple.keyId,
      BCR_APNS_TEAM_ID: apple.teamId, BCR_APNS_TOPIC: apple.topic }, admin })
    assert.deepEqual(worker.channels, ['push'])
    worker.close()
  } finally { await rm(dir, { recursive: true, force: true }) }
})
