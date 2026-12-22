// node --experimental-strip-types --test supabase/functions/bcr-analyst/handler.test.ts
// Base et Apple simulés : aucun appel réseau.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createHandler, Refusal, type Env, type Transaction } from './handler.ts'

const base = 'https://tfhofsevbgrdeypryuqk.supabase.co', token = '02b6c201-8f11-4450-99cc-f6aaf16c9226'
const report = '11111111-2222-4333-8444-555555555555'
const env: Env = { base, publicKey: 'sb_publishable_x', secret: 'sb_secret_x', allowedBases: [base] }
const unit: Transaction = { transactionId: '22', productId: 'ca.bcrapp.analyst.single', type: 'Consumable', quantity: 1,
  inAppOwnershipType: 'PURCHASED', appAccountToken: token.toUpperCase(), environment: 'Sandbox', purchaseDate: 10, signedDate: 100 }
const monthly = { ...unit, transactionId: '23', productId: 'ca.bcrapp.premium.monthly', type: 'Auto-Renewable Subscription', expiresDate: 5000 }

function fixture({ tx = unit, wallet = { ok: true, token } as any, record = { ok: true } as any, custom = {} as Partial<Env> } = {}) {
  const calls: { name: string; body: any; headers: Record<string, string> }[] = []
  const http = async (url: any, init: any) => {
    const name = String(url).split('/').pop()!
    calls.push({ name, body: JSON.parse(init.body), headers: init.headers })
    const reply = name === 'bcr_analyst_wallet_v1' ? wallet : record
    return typeof reply === 'number' ? new Response('{}', { status: reply }) : Response.json(reply)
  }
  const verifier = {
    transaction: async (v: string) => { if (v === 'later') throw new Refusal(503); if (v !== 'valid') throw new Refusal(422); return tx },
    notification: async (v: string) => { if (v === 'test') return {}; if (v !== 'valid') throw new Refusal(422); return { data: { signedTransactionInfo: 'valid' } } }
  }
  const handle = createHandler({ ...env, ...custom }, verifier, http as typeof fetch)
  const post = (path: string, body: unknown = {}, headers: Record<string, string> = { authorization: 'Bearer a.b.c' }) =>
    handle(new Request(base + '/functions/v1/bcr-analyst/v1/' + path, { method: 'POST', headers, body: typeof body === 'string' ? body : JSON.stringify(body) }))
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
  for (const [code, status] of [['session_required', 401], ['onboarding_required', 403], ['exhausted', 409], ['autre', 503]] as const)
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
  assert.equal((await f.handle(new Request(base + '/functions/v1/bcr-analyst/v1/access'))).status, 404)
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
  for (const [tx, revoked] of [[monthly, false], [{ ...monthly, revocationDate: 200 }, true], [{ ...monthly, isUpgraded: true }, true]] as const) {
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
