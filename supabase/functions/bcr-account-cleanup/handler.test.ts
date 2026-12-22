// node --experimental-strip-types --test supabase/functions/bcr-account-cleanup/handler.test.ts
// Supabase et Stripe sont simulés : aucun appel réseau, aucune clé réelle.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createHandler, type Env } from './handler.ts'

const base = 'https://tfhofsevbgrdeypryuqk.supabase.co', prod = 'https://lzqcugneykyvfzttbjdm.supabase.co'
const env: Env = { base, secret: 'sb_secret_x', stripeKey: 'sk_test_fake', allowedBases: [base, prod], liveBase: prod }
const file = (id: number, bucket: string, target: string) => ({ id, kind: 'file', bucket, target })
const plan = (id: number, target = 'cs_test_abc') => ({ id, kind: 'subscription', bucket: '', target })
const session = (over: object = {}) => ({ mode: 'subscription', status: 'complete',
  subscription: { id: 'sub_1', status: 'active', metadata: { product: 'bcr_photo_monthly' } }, ...over })

function fixture(items: object[], replies: Record<string, unknown> = {}, custom: Partial<Env> = {}) {
  const calls: string[] = []; let done: number[] = []
  const http = async (input: any, init: any) => {
    const url = String(input).replace(/^https:\/\/[^/]+/, ''), key = init.method + ' ' + url.split('?')[0]
    calls.push(key)
    if (key.endsWith('claim_v1')) return Response.json({ ok: true, items })
    if (key.endsWith('done_v1')) { done = JSON.parse(init.body).p_ids; return Response.json({ ok: true, done: done.length }) }
    const reply = replies[key]
    if (typeof reply === 'number') return new Response('{"secret":"x"}', { status: reply })
    if (reply === undefined && !url.startsWith('/storage')) return new Response('{}', { status: 404 })
    return Response.json(reply ?? [])
  }
  const run = () => createHandler({ ...env, ...custom }, http as typeof fetch)(new Request('https://x/', { method: 'POST' }))
  return { run, calls, done: () => done }
}

test('fichiers effacés par conteneur, tâches closes', async () => {
  const f = fixture([file(1, 'bcr-avatars', 'BCR-1/avatar.jpg'), file(2, 'bcr-originals', 'a/source'), file(3, 'bcr-originals', 'b/source')])
  assert.deepEqual(await (await f.run()).json(), { ok: true, claimed: 3, done: 3 })
  assert.deepEqual(f.calls.filter(c => c.startsWith('DELETE')), ['DELETE /storage/v1/object/bcr-avatars', 'DELETE /storage/v1/object/bcr-originals'])
  assert.deepEqual(f.done(), [1, 2, 3])
})
test('un échec Storage laisse sa tâche en file sans bloquer les autres', async () => {
  const f = fixture([file(1, 'bcr-avatars', 'x/avatar.jpg'), file(2, 'bcr-previews', 'a/thumb')], { 'DELETE /storage/v1/object/bcr-avatars': 500 })
  await f.run(); assert.deepEqual(f.done(), [2])
})
test('abonnement actif arrêté tout de suite', async () => {
  const f = fixture([plan(7)], { 'GET /v1/checkout/sessions/cs_test_abc': session(), 'DELETE /v1/subscriptions/sub_1': {} })
  await f.run(); assert.ok(f.calls.includes('DELETE /v1/subscriptions/sub_1')); assert.deepEqual(f.done(), [7])
})
test('abonnement déjà terminé : rien à annuler', async () => {
  const f = fixture([plan(7)], { 'GET /v1/checkout/sessions/cs_test_abc': session({ subscription: { id: 'sub_1', status: 'canceled', metadata: { product: 'bcr_photo_monthly' } } }) })
  await f.run(); assert.equal(f.calls.some(c => c.startsWith('DELETE')), false); assert.deepEqual(f.done(), [7])
})
test('caisse encore ouverte : fermée pour empêcher un paiement', async () => {
  const f = fixture([plan(7)], { 'GET /v1/checkout/sessions/cs_test_abc': session({ status: 'open', subscription: null }),
    'POST /v1/checkout/sessions/cs_test_abc/expire': {} })
  await f.run(); assert.ok(f.calls.includes('POST /v1/checkout/sessions/cs_test_abc/expire')); assert.deepEqual(f.done(), [7])
})
test('Stripe en échec, session inconnue ou autre produit : tâche gardée', async () => {
  for (const replies of [{ 'GET /v1/checkout/sessions/cs_test_abc': 404 },
    { 'GET /v1/checkout/sessions/cs_test_abc': session(), 'DELETE /v1/subscriptions/sub_1': 500 },
    { 'GET /v1/checkout/sessions/cs_test_abc': session({ subscription: { id: 'sub_1', status: 'active', metadata: {} } }) }]) {
    const f = fixture([plan(7)], replies); await f.run(); assert.deepEqual(f.done(), [])
  }
})
test('clé absente, clé live hors production ou mode différent : aucun appel à Stripe', async () => {
  for (const [custom, target] of [[{ stripeKey: '' }, 'cs_test_abc'], [{ stripeKey: 'sk_live_a' }, 'cs_live_abc'],
    [{ base: prod, stripeKey: 'sk_live_a' }, 'cs_test_abc']] as [Partial<Env>, string][]) {
    const f = fixture([plan(7, target)], {}, custom); await f.run()
    assert.equal(f.calls.some(c => c.includes('/v1/checkout')), false); assert.deepEqual(f.done(), [])
  }
})
test('mauvais projet ou mauvaise méthode refusés', async () => {
  const f = fixture([], {}, { base: 'https://autre.supabase.co' })
  assert.equal((await f.run()).status, 503); assert.equal(f.calls.length, 0)
  assert.equal((await createHandler(env, fetch)(new Request('https://x/'))).status, 405)
})
