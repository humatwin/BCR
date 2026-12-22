// Achats Analyste : base simulée, chaîne de certificats fabriquée avec openssl. Aucun appel réseau.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash, createPrivateKey, sign } from 'node:crypto'
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { createAnalystService, createHandler, Refusal } from './analyst.mjs'
import { appleRootG3, appleVerifier } from './apple.mjs'
import { createLocalServer } from './server.mjs'

const base = 'https://tfhofsevbgrdeypryuqk.supabase.co', token = '02b6c201-8f11-4450-99cc-f6aaf16c9226'
const report = '11111111-2222-4333-8444-555555555555'
const env = { base, publicKey: 'sb_publishable_x', secret: 'sb_secret_x' }
const unit = { transactionId: '22', productId: 'ca.bcrapp.analyst.single', type: 'Consumable', quantity: 1,
  inAppOwnershipType: 'PURCHASED', appAccountToken: token.toUpperCase(), environment: 'Sandbox', purchaseDate: 10, signedDate: 100 }
const monthly = { ...unit, transactionId: '23', productId: 'ca.bcrapp.premium.monthly', type: 'Auto-Renewable Subscription', expiresDate: 5000 }

function fixture({ tx = unit, wallet = { ok: true, token }, record = { ok: true }, custom = {} } = {}) {
  const calls = []
  const http = async (url, init) => {
    const name = String(url).split('/').pop()
    calls.push({ name, body: JSON.parse(init.body), headers: init.headers })
    const reply = name === 'bcr_analyst_wallet_v1' ? wallet : record
    return typeof reply === 'number' ? new Response('{}', { status: reply }) : Response.json(reply)
  }
  const verifier = {
    transaction: async (v) => { if (v === 'later') throw new Refusal(503); if (v !== 'valid') throw new Refusal(422); return tx },
    notification: async (v) => { if (v === 'test') return {}; if (v !== 'valid') throw new Refusal(422); return { data: { signedTransactionInfo: 'valid' } } }
  }
  const handle = createHandler({ ...env, ...custom }, verifier, http)
  const post = (path, body = {}, headers = { authorization: 'Bearer a.b.c' }) =>
    handle(new Request(base + '/analyst/v1/' + path, { method: 'POST', headers, body: typeof body === 'string' ? body : JSON.stringify(body) }))
  const records = () => calls.filter(c => c.name === 'bcr_analyst_record_v1').map(c => c.body.p_tx)
  return { post, calls, records, handle }
}

test('droits et débit : jeton du compte transmis, jamais la clé serveur', async () => {
  const f = fixture()
  assert.equal((await f.post('access')).status, 200)
  assert.equal((await f.post('consume', { report, source: 'credit', unlimited: true })).status, 200)
  assert.deepEqual(f.calls.map(c => c.body), [{}, { p_report: report, p_source: 'credit' }])
  assert.ok(f.calls.every(c => c.headers.authorization === 'Bearer a.b.c' && c.headers.apikey === 'sb_publishable_x'))
})
test('refus de la base traduits pour l’app', async () => {
  for (const [code, status] of [['session_required', 401], ['onboarding_required', 403], ['exhausted', 409], ['autre', 503]])
    assert.equal((await fixture({ wallet: { ok: false, code } }).post('access')).status, status)
  assert.equal((await fixture({ wallet: 401 }).post('access')).status, 401)
  assert.equal((await fixture({ wallet: 500 }).post('access')).status, 503)
})
test('demandes invalides arrêtées avant la base', async () => {
  const f = fixture()
  assert.equal((await f.post('access', {}, {})).status, 401)
  assert.equal((await f.post('consume', { report: 'x' })).status, 400)
  assert.equal((await f.post('access', '[')).status, 400)
  assert.equal((await f.post('access', '[]')).status, 400)
  assert.equal((await f.post('access', { x: 'a'.repeat(140000) })).status, 413)
  assert.equal((await f.post('autre')).status, 404)
  assert.equal((await f.handle(new Request(base + '/analyst/v1/access'))).status, 404)
  assert.equal(f.calls.length, 0)
  assert.equal((await fixture({ custom: { secret: '' } }).post('access')).status, 503)
  assert.equal((await fixture({ custom: { base: 'https://autre.supabase.co' } }).post('access')).status, 503)
})
test('achat vérifié puis inscrit avec la clé serveur', async () => {
  const f = fixture()
  assert.equal((await f.post('transaction', { transaction: 'valid' })).status, 200)
  assert.deepEqual(f.calls.map(c => c.name), ['bcr_analyst_wallet_v1', 'bcr_analyst_record_v1', 'bcr_analyst_wallet_v1'])
  assert.equal(f.calls[1].headers.apikey, 'sb_secret_x')
  assert.equal(f.calls[1].headers.authorization, undefined)
  assert.deepEqual(f.records()[0], { transactionId: '22', productId: 'ca.bcrapp.analyst.single', appAccountToken: token.toUpperCase(),
    environment: 'Sandbox', purchaseDate: 10, signedDate: 100, expiresDate: null, revoked: false })
})
test('mauvaise signature, vérification à reprendre et achat d’un autre compte : rien d’inscrit', async () => {
  const f = fixture()
  assert.equal((await f.post('transaction', { transaction: 'faux' })).status, 422)
  assert.equal((await f.post('transaction', { transaction: 'later' })).status, 503)
  assert.equal((await f.post('transaction', {})).status, 400)
  assert.equal(f.records().length, 0)
  const other = fixture({ tx: { ...unit, appAccountToken: report } })
  assert.equal((await other.post('transaction', { transaction: 'valid' })).status, 403)
  assert.equal(other.records().length, 0)
  assert.equal((await fixture({ record: { ok: false, code: 'conflict' } }).post('transaction', { transaction: 'valid' })).status, 403)
})
test('champs incohérents refusés', async () => {
  for (const bad of [{ quantity: 5 }, { productId: 'autre' }, { type: 'Non-Consumable' }, { inAppOwnershipType: 'FAMILY_SHARED' },
    { transactionId: 'x' }, { signedDate: undefined }, { productId: monthly.productId, type: monthly.type },
    { ...monthly, expiresDate: 5 }]) {
    const f = fixture({ tx: { ...unit, ...bad } })
    assert.equal((await f.post('transaction', { transaction: 'valid' })).status, 400, JSON.stringify(bad))
    assert.equal(f.records().length, 0)
  }
})
test('notifications d’Apple : renouvellement, remboursement, changement de forfait', async () => {
  for (const [tx, revoked] of [[monthly, false], [{ ...monthly, revocationDate: 200 }, true], [{ ...monthly, isUpgraded: true }, true]]) {
    const f = fixture({ tx })
    assert.equal((await f.post('notifications', { signedPayload: 'valid' }, {})).status, 200)
    assert.equal(f.records()[0].revoked, revoked)
    assert.equal(f.records()[0].expiresDate, 5000)
  }
})
test('notifications sans suite : test, sans compte, compte supprimé ; panne : Apple réessaie', async () => {
  const f = fixture()
  assert.equal((await f.post('notifications', { signedPayload: 'test' }, {})).status, 200)
  assert.equal((await f.post('notifications', { signedPayload: 'faux' }, {})).status, 422)
  assert.equal(f.calls.length, 0)
  const none = fixture({ tx: { ...unit, appAccountToken: undefined } })
  assert.equal((await none.post('notifications', { signedPayload: 'valid' }, {})).status, 200)
  assert.equal(none.records().length, 0)
  assert.equal((await fixture({ record: { ok: false, code: 'unknown_account' } }).post('notifications', { signedPayload: 'valid' }, {})).status, 200)
  assert.equal((await fixture({ record: 500 }).post('notifications', { signedPayload: 'valid' }, {})).status, 503)
})

// Vérification des signatures
const dir = mkdtempSync(tmpdir() + '/bcr-pki-')
const ssl = (...args) => execFileSync('openssl', args, { cwd: dir, stdio: 'pipe' })
function issue(name, extensions, issuer) {
  writeFileSync(dir + '/' + name + '.ext', extensions)
  ssl('ecparam', '-name', issuer && name.startsWith('leaf') ? 'prime256v1' : 'secp384r1', '-genkey', '-noout', '-out', name + '.key')
  ssl('req', '-new', '-key', name + '.key', '-subj', '/CN=BCR test ' + name, '-out', name + '.csr')
  ssl('x509', '-req', '-in', name + '.csr', '-days', '30', '-sha384', '-extfile', name + '.ext', '-out', name + '.pem',
    ...(issuer ? ['-CA', issuer + '.pem', '-CAkey', issuer + '.key', '-CAcreateserial'] : ['-signkey', name + '.key']))
  ssl('x509', '-in', name + '.pem', '-outform', 'der', '-out', name + '.der')
}
const ca = 'basicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign,cRLSign\n'
issue('root', ca); issue('inter', ca + '1.2.840.113635.100.6.2.1=ASN1:NULL\n', 'root')
issue('leaf', 'basicConstraints=critical,CA:FALSE\n1.2.840.113635.100.6.11.1=ASN1:NULL\n', 'inter')
issue('leafplain', 'basicConstraints=critical,CA:FALSE\n', 'inter')
issue('rogue', ca)
const der = (name) => readFileSync(dir + '/' + name + '.der').toString('base64')
const encode = (v) => Buffer.from(JSON.stringify(v)).toString('base64url')
function jws(payload, leaf = 'leaf', key = leaf) {
  const body = encode({ alg: 'ES256', x5c: [der(leaf), der('inter'), der('root')] }) + '.' + encode(payload)
  return body + '.' + sign('sha256', Buffer.from(body), { key: createPrivateKey(readFileSync(dir + '/' + key + '.key')), dsaEncoding: 'ieee-p1363' }).toString('base64url')
}
const options = { bundleId: 'com.badmintoncanada.bcr', appId: 6758222166, environments: ['Production', 'Sandbox'], roots: [der('root')], online: false }
const tx = { bundleId: options.bundleId, environment: 'Sandbox', transactionId: '1', signedDate: Date.now() }
const verifier = appleVerifier(options)
const status = code => e => e.status === code

test('racine Apple G3 authentique', () => {
  assert.equal(createHash('sha256').update(Buffer.from(appleRootG3, 'base64')).digest('hex'),
    '63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179')
})
test('transaction et notification signées acceptées', async () => {
  assert.equal((await verifier.transaction(jws(tx))).transactionId, '1')
  assert.equal((await verifier.transaction(jws({ ...tx, environment: 'Production' }))).environment, 'Production')
  const data = { bundleId: options.bundleId, environment: 'Production', appAppleId: options.appId, signedTransactionInfo: 'x' }
  assert.equal((await verifier.notification(jws({ notificationType: 'REFUND', signedDate: Date.now(), data }))).data?.signedTransactionInfo, 'x')
  await assert.rejects(verifier.notification(jws({ data: { ...data, appAppleId: 1 }, signedDate: Date.now() })), status(422))
})
test('contenu modifié, clé étrangère, autre app, autre environnement refusés', async () => {
  const [h, , s] = jws(tx).split('.')
  const refused = [h + '.' + encode({ ...tx, transactionId: '2' }) + '.' + s, jws(tx, 'leaf', 'leafplain'), jws(tx, 'leafplain'),
    jws({ ...tx, bundleId: 'autre' }), jws({ ...tx, environment: 'Xcode' }), encode({ alg: 'none' }) + '.' + encode(tx) + '.', 'x', '']
  for (const [i, value] of refused.entries()) await assert.rejects(verifier.transaction(value), status(422), 'cas ' + i)
})
test('racine inconnue refusée, y compris la vraie racine d’Apple pour une chaîne fabriquée', async () => {
  await assert.rejects(appleVerifier({ ...options, roots: [der('rogue')] }).transaction(jws(tx)), status(422))
  await assert.rejects(appleVerifier({ ...options, roots: undefined }).transaction(jws(tx)), status(422))
})
test('staging refuse un achat de production', async () => {
  await assert.rejects(appleVerifier({ ...options, environments: ['Sandbox'] }).transaction(jws({ ...tx, environment: 'Production' })), status(422))
})

test('même serveur que le service média, sans toucher à ses routes', async t => {
  const analyst = createAnalystService({ BCR_SUPABASE_URL: base, BCR_PUBLISHABLE_KEY: 'x', BCR_STORAGE_SECRET: 'x' })
  const server = createLocalServer({ handle: async () => Response.json({ media: true }) }, { env: {} }, analyst)
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve))
  t.after(() => server.close())
  const post = (path, body) => fetch('http://127.0.0.1:' + server.address().port + path, { method: 'POST', body })
  assert.deepEqual(await (await post('/bcr_media_url_v1', '{}')).json(), { media: true })
  assert.equal((await post('/analyst/v1/access', '{}')).status, 401)
  assert.equal((await post('/analyst/autre', '{}')).status, 404)
  assert.equal((await post('/analyst/v1/notifications', '{"signedPayload":"faux"}')).status, 422)
})
