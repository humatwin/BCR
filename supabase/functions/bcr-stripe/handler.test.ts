// node --experimental-strip-types --test supabase/functions/bcr-stripe/handler.test.ts
// Supabase et Stripe sont simulés : aucun appel réseau, aucune clé réelle.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createHash, createHmac } from 'node:crypto'
import { createHandler, form, verify, accountState, orderEvent, configured, problems, errorInfo, type Env } from './handler.ts'

const base = 'https://tfhofsevbgrdeypryuqk.supabase.co'
const prod = 'https://lzqcugneykyvfzttbjdm.supabase.co'
const env: Env = { base, allowedBases: [base, prod], liveBase: prod, publicKey: 'sb_publishable_x', secret: 'sb_secret_x',
  stripeKey: 'sk_test_fake', webhookSecrets: ['whsec_fakesecret'], publicUrl: 'https://bcrapp.ca' }
const NOW = 1_800_000_000_000
const jwt = 'Bearer eyJfake.token.sig'
const media = '00000000-0000-4000-a000-000000000001'
const order = '00000000-0000-4000-b000-000000000001'
const user = '00000000-0000-4000-c000-000000000001'

type Call = { url: string, method: string, headers: Headers, body: string }
function fixture(rpcs: Record<string, (body: any, h: Headers) => any>, stripe: Record<string, (body: string, h: Headers) => any> = {}) {
  const calls: Call[] = []
  const fetch = async (input: any, init: any = {}) => {
    const url = String(input), headers = new Headers(init.headers), body = init.body ?? ''
    calls.push({ url, method: init.method, headers, body })
    if (url.startsWith(base + '/rest/v1/rpc/')) {
      const name = url.split('/').pop()!
      const fn = rpcs[name]
      if (!fn) return new Response('{}', { status: 404 })
      return Response.json(fn(JSON.parse(body), headers))
    }
    const path = url.replace('https://api.stripe.com', '').split('?')[0]
    const key = `${init.method} ${path}`
    const fn = stripe[key]
    if (!fn) return new Response('{"error":{}}', { status: 400 })
    const out = fn(body, headers)
    return Response.json(out?.__body ?? out, { status: out?.__status ?? 200 })
  }
  const handle = createHandler(env, { fetch: fetch as typeof globalThis.fetch, now: () => NOW })
  const post = (name: string, body: unknown = {}, auth = jwt, extra: Record<string, string> = {}) => {
    const text = typeof body === 'string' ? body : JSON.stringify(body)
    return handle(new Request('https://x.supabase.co/functions/v1/bcr-stripe/' + name, { method: 'POST',
      headers: { authorization: auth, 'content-type': 'application/json', 'content-length': String(text.length), ...extra }, body: text }))
  }
  return { post, calls, handle }
}
const sign = (body: string, t = NOW / 1000, secret = 'whsec_fakesecret') =>
  `t=${t},v1=${createHmac('sha256', secret).update(`${t}.${body}`).digest('hex')}`

test('configuration : clé live hors production, mauvais projet ou URL invalide refusés', async () => {
  assert.equal(configured(env), true)
  assert.equal(configured({ ...env, stripeKey: 'sk_live_abc' }), false)
  assert.equal(configured({ ...env, stripeKey: 'rk_live_abc' }), false)
  assert.equal(configured({ ...env, base: 'https://autre.supabase.co' }), false)
  // Production : clé de test ou live acceptée ; la clé live reste refusée sur staging.
  assert.equal(configured({ ...env, base: prod }), true)
  assert.equal(configured({ ...env, base: prod, stripeKey: 'sk_live_abc' }), true)
  assert.equal(configured({ ...env, base: prod, stripeKey: 'rk_live_abc' }), true)
  assert.deepEqual(problems({ ...env, base: prod, stripeKey: 'sk_live_' }), ['stripe_key_format'])
  assert.equal(configured({ ...env, publicUrl: 'http://bcrapp.ca' }), false)
  // Diagnostic : noms des réglages fautifs, jamais leur valeur.
  assert.deepEqual(problems({ ...env, webhookSecrets: [] }), ['webhook_secret_missing'])
  assert.deepEqual(problems({ ...env, stripeKey: 'pk_test_abc' }), ['stripe_key_format'])
  assert.deepEqual(problems({ ...env, stripeKey: 'sk_live_abc' }), ['stripe_key_live'])
  assert.deepEqual(problems({ ...env, stripeKey: '' }), ['stripe_key_missing'])
  assert.ok(!JSON.stringify(problems({ ...env, stripeKey: 'pk_test_secretvalue' })).includes('secretvalue'))
  const { post, calls } = fixture({})
  const handle = createHandler({ ...env, stripeKey: 'sk_live_abc' }, { fetch: (() => { throw Error('réseau') }) as any, now: () => NOW })
  const r = await handle(new Request('https://x/bcr-stripe/bcr_stripe_onboard_v1', { method: 'POST' }))
  assert.equal(r.status, 503); assert.equal((await r.json()).code, 'configuration')
  assert.equal(calls.length, 0); void post
})

test('formulaire imbriqué de l’API v1', () => {
  assert.deepEqual(form({ a: 1, b: { c: 'x y' }, d: [{ e: 2 }], f: null }),
    ['a=1', 'b%5Bc%5D=x%20y', 'd%5B0%5D%5Be%5D=2'])
})

test('signature du webhook : valide, falsifiée, périmée, autre secret', async () => {
  const body = '{"id":"evt_1"}'
  assert.equal(await verify(body, sign(body), ['whsec_fakesecret'], NOW / 1000), true)
  assert.equal(await verify(body + ' ', sign(body), ['whsec_fakesecret'], NOW / 1000), false)
  assert.equal(await verify(body, sign(body, NOW / 1000 - 301), ['whsec_fakesecret'], NOW / 1000), false)
  assert.equal(await verify(body, sign(body, NOW / 1000, 'whsec_other'), ['whsec_fakesecret'], NOW / 1000), false)
  assert.equal(await verify(body, sign(body, NOW / 1000, 'whsec_other'), ['whsec_fakesecret', 'whsec_other'], NOW / 1000), true)
  assert.equal(await verify(body, '', ['whsec_fakesecret'], NOW / 1000), false)
})

test('état du compte v2 et correspondance des événements', () => {
  assert.deepEqual(accountState({ configuration: { merchant: { capabilities: { card_payments: { status: 'active' },
    stripe_balance: { payouts: { status: 'pending' } } } } }, requirements: { summary: { minimum_deadline: { status: 'eventually_due' } } } }),
    { charges: true, payouts: false, requirements: 'eventually_due' })
  assert.deepEqual(accountState({}), { charges: false, payouts: false, requirements: 'none' })
  assert.equal(orderEvent({ type: 'checkout.session.completed', data: { object: { payment_status: 'unpaid' } } }), null)
  assert.deepEqual(orderEvent({ type: 'checkout.session.completed', data: { object: { id: 'cs_1', payment_status: 'paid', payment_intent: 'pi_1', amount_total: 500 } } }),
    { status: 'paid', session: 'cs_1', intent: 'pi_1', amount: 500 })
  assert.equal(orderEvent({ type: 'charge.refunded', data: { object: { amount: 500, amount_refunded: 100 } } }), null)
  assert.equal(orderEvent({ type: 'charge.refunded', data: { object: { amount: 500, amount_refunded: 500, payment_intent: 'pi_1' } } })?.status, 'refunded')
  assert.equal(orderEvent({ type: 'payout.paid', data: { object: {} } }), null)
})

test('inscription : création du compte (frais et pertes au photographe) puis lien Stripe', async () => {
  const { post, calls } = fixture({
    bcr_stripe_account_v1: () => ({ ok: true, user_id: user, sales_open: true, connected: false }),
    bcr_stripe_account_get_v1: () => ({ ok: true, account_id: null }),
    bcr_stripe_account_save_v1: b => ({ ok: true, account_id: b.p_account, created: true })
  }, {
    'POST /v2/core/accounts': () => ({ id: 'acct_1TestPhoto00001' }),
    'POST /v2/core/account_links': () => ({ url: 'https://connect.stripe.com/setup/x', expires_at: 'z' })
  })
  const r = await post('bcr_stripe_onboard_v1')
  assert.equal(r.status, 200)
  assert.deepEqual(await r.json(), { ok: true, url: 'https://connect.stripe.com/setup/x', expires_at: 'z' })
  const create = calls.find(c => c.url.endsWith('/v2/core/accounts'))!
  const body = JSON.parse(create.body)
  assert.deepEqual(body.defaults.responsibilities, { fees_collector: 'stripe', losses_collector: 'stripe' })
  assert.equal(body.dashboard, 'full')
  assert.equal(body.configuration.merchant.capabilities.card_payments.requested, true)
  assert.equal(create.headers.get('idempotency-key'), 'bcr-account-' + user)
  assert.equal(create.headers.get('authorization'), 'Bearer sk_test_fake')
  const link = JSON.parse(calls.find(c => c.url.endsWith('/v2/core/account_links'))!.body)
  assert.equal(link.account, 'acct_1TestPhoto00001')
  assert.equal(link.use_case.account_onboarding.return_url, 'https://bcrapp.ca/photographe/stripe/retour')
  assert.equal('configurations' in link.use_case.account_onboarding, false)
  // Le JWT de l'utilisateur ne sert qu'à sa propre RPC ; les RPC serveur utilisent la clé serveur.
  const own = calls.find(c => c.url.endsWith('/bcr_stripe_account_v1'))!
  assert.equal(own.headers.get('authorization'), jwt)
  assert.equal(calls.find(c => c.url.endsWith('/bcr_stripe_account_save_v1'))!.headers.get('apikey'), 'sb_secret_x')
})

test('inscription : compte existant réutilisé, non-photographe refusé', async () => {
  const { post, calls } = fixture({
    bcr_stripe_account_v1: () => ({ ok: true, user_id: user, sales_open: true, connected: true }),
    bcr_stripe_account_get_v1: () => ({ ok: true, account_id: 'acct_1TestPhoto00001' })
  }, { 'POST /v2/core/account_links': () => ({ url: 'https://connect.stripe.com/setup/y' }) })
  assert.equal((await post('bcr_stripe_onboard_v1')).status, 200)
  assert.equal(calls.some(c => c.url.endsWith('/v2/core/accounts')), false)
  const denied = fixture({ bcr_stripe_account_v1: () => ({ ok: false, code: 'photographer_required' }) })
  const r = await denied.post('bcr_stripe_onboard_v1')
  assert.equal(r.status, 403); assert.equal((await r.json()).code, 'photographer_required')
  assert.equal(denied.calls.some(c => c.url.includes('api.stripe.com')), false)
})

test('statut : relecture du compte chez Stripe et synchronisation', async () => {
  let synced: any
  const { post } = fixture({
    bcr_stripe_account_v1: () => ({ ok: true, user_id: user, connected: true, charges_ready: synced?.p_charges ?? false }),
    bcr_stripe_account_get_v1: () => ({ ok: true, account_id: 'acct_1TestPhoto00001' }),
    bcr_stripe_account_sync_v1: b => { synced = b; return { ok: true } }
  }, { 'GET /v2/core/accounts/acct_1TestPhoto00001': () => ({ configuration: { merchant: { capabilities: { card_payments: { status: 'active' } } } } }) })
  const r = await post('bcr_stripe_status_v1')
  const data = await r.json()
  assert.equal(data.charges_ready, true)
  assert.equal(data.dashboard_url, 'https://dashboard.stripe.com/')
  assert.deepEqual(synced, { p_account: 'acct_1TestPhoto00001', p_charges: true, p_payouts: false, p_requirements: 'none' })
})

test('caisse : charge directe sur le compte du photographe avec la commission BCR', async () => {
  const { post, calls } = fixture({
    bcr_photo_checkout_v1: () => ({ ok: true, order_id: order, amount_cents: 500, currency: 'cad' }),
    bcr_photo_order_stripe_v1: () => ({ ok: true, order_id: order, account_id: 'acct_1TestPhoto00001', amount_cents: 500, fee_cents: 50, currency: 'cad' }),
    bcr_photo_order_session_v1: b => ({ ok: b.p_session === 'cs_test_abc' })
  }, { 'POST /v1/checkout/sessions': () => ({ id: 'cs_test_abc', url: 'https://checkout.stripe.com/c/pay/cs_test_abc' }) })
  const r = await post('bcr_photo_checkout_v1', { p_media: media })
  assert.equal(r.status, 200)
  assert.deepEqual(await r.json(), { ok: true, url: 'https://checkout.stripe.com/c/pay/cs_test_abc', order_id: order })
  const s = calls.find(c => c.url.endsWith('/v1/checkout/sessions'))!
  assert.equal(s.headers.get('stripe-account'), 'acct_1TestPhoto00001')
  assert.equal(s.headers.get('idempotency-key'), 'bcr-order-' + order)
  const p = new URLSearchParams(s.body)
  assert.equal(p.get('payment_intent_data[application_fee_amount]'), '50')
  assert.equal(p.get('line_items[0][price_data][unit_amount]'), '500')
  assert.equal(p.get('line_items[0][price_data][currency]'), 'cad')
  assert.equal(p.get('mode'), 'payment')
  assert.equal(p.get('expires_at'), String(NOW / 1000 + 1800))
  assert.equal(p.get('metadata[bcr_order]'), order)
  assert.ok(p.get('success_url')!.includes('{CHECKOUT_SESSION_ID}'))
})

test('caisse : refus de la base sans appel à Stripe, entrée invalide, sans session', async () => {
  const { post, calls } = fixture({ bcr_photo_checkout_v1: () => ({ ok: false, code: 'already_purchased' }) })
  const r = await post('bcr_photo_checkout_v1', { p_media: media })
  assert.equal(r.status, 409); assert.equal((await r.json()).code, 'already_purchased')
  assert.equal((await post('bcr_photo_checkout_v1', { p_media: 'x' })).status, 400)
  assert.equal((await post('bcr_photo_checkout_v1', { p_media: media }, '')).status, 401)
  assert.equal((await post('inconnu')).status, 404)
  assert.equal(calls.some(c => c.url.includes('api.stripe.com')), false)
})

test('caisse : panne Stripe sans fuite de détail', async () => {
  const { post } = fixture({
    bcr_photo_checkout_v1: () => ({ ok: true, order_id: order }),
    bcr_photo_order_stripe_v1: () => ({ ok: true, order_id: order, account_id: 'acct_1TestPhoto00001', amount_cents: 500, fee_cents: 50, currency: 'cad' })
  })
  const r = await post('bcr_photo_checkout_v1', { p_media: media })
  assert.equal(r.status, 503); assert.deepEqual(await r.json(), { ok: false, code: 'payment_unavailable' })
})

test('erreur Stripe : seuls le code et le paramètre sont journalisés', async () => {
  const { post } = fixture({
    bcr_photo_checkout_v1: () => ({ ok: true, order_id: order }),
    bcr_photo_order_stripe_v1: () => ({ ok: true, order_id: order, account_id: 'acct_1TestPhoto00001', amount_cents: 500, fee_cents: 50, currency: 'cad' })
  }, { 'POST /v1/checkout/sessions': () => ({ __status: 400, __body: { error: { code: 'parameter_invalid',
    param: 'payment_intent_data[application_fee_amount]', message: 'secret sk_test_leak buyer@example.com' } } }) })
  const logged: string[] = []
  const warn = console.warn
  console.warn = (...a: unknown[]) => { logged.push(a.join(' ')) }
  try {
    const r = await post('bcr_photo_checkout_v1', { p_media: media })
    assert.equal(r.status, 503); assert.deepEqual(await r.json(), { ok: false, code: 'payment_unavailable' })
  } finally { console.warn = warn }
  assert.deepEqual(logged, ['stripe:400:parameter_invalid:payment_intent_data[application_fee_amount]'])
})

test('webhook : paiement Connect signé transmis à la base, signature invalide refusée', async () => {
  let got: any
  const { post } = fixture({ bcr_stripe_event_v1: b => { got = b; return { ok: true, state: 'paid' } } })
  const event = JSON.stringify({ id: 'evt_test_1', type: 'checkout.session.completed', account: 'acct_1TestPhoto00001',
    data: { object: { id: 'cs_test_abc', payment_status: 'paid', payment_intent: 'pi_test_abc', amount_total: 500 } } })
  const bad = await post('webhook', event, '', { 'stripe-signature': sign(event, NOW / 1000, 'whsec_wrong') })
  assert.equal(bad.status, 400); assert.equal(got, undefined)
  const ok = await post('webhook', event, '', { 'stripe-signature': sign(event) })
  assert.equal(ok.status, 200)
  assert.deepEqual(got, { p_event: 'evt_test_1', p_type: 'checkout.session.completed', p_status: 'paid',
    p_account: 'acct_1TestPhoto00001', p_session: 'cs_test_abc', p_intent: 'pi_test_abc', p_amount: 500 })
})

test('webhook : événement de la plateforme ou sans intérêt ignoré, événement v2 synchronise le compte', async () => {
  let synced = 0
  const { post, calls } = fixture({ bcr_stripe_account_sync_v1: () => { synced++; return { ok: true } } },
    { 'GET /v2/core/accounts/acct_1TestPhoto00001': () => ({}) })
  const platform = JSON.stringify({ id: 'evt_2', type: 'checkout.session.completed', data: { object: { payment_status: 'paid' } } })
  assert.deepEqual(await (await post('webhook', platform, '', { 'stripe-signature': sign(platform) })).json(), { ok: true, ignored: true })
  const thin = JSON.stringify({ id: 'evt_3', object: 'v2.core.event', type: 'v2.core.account[requirements].updated',
    related_object: { id: 'acct_1TestPhoto00001', type: 'v2.core.account' } })
  assert.equal((await post('webhook', thin, '', { 'stripe-signature': sign(thin) })).status, 200)
  assert.equal(synced, 1)
  assert.equal(calls.some(c => c.url.includes('bcr_stripe_event_v1')), false)
})

test('aucune empreinte de secret dans le module', async () => {
  const { readFile } = await import('node:fs/promises')
  const src = await readFile(new URL('./handler.ts', import.meta.url), 'utf8')
  assert.equal(/sk_(test|live)_[A-Za-z0-9]{10,}|whsec_[A-Za-z0-9]{10,}/.test(src), false)
  void createHash
})

test('erreur Stripe v2 : noms des champs fautifs sans les messages', () => {
  assert.deepEqual(errorInfo({ error: { type: 'invalid_request_error', code: 'invalid_fields', message: 'sk_test_leak',
    invalid_fields: [{ field: 'use_case.account_onboarding.configurations', message: 'secret' }] } }),
    ['invalid_fields', 'use_case.account_onboarding.configurations'])
  assert.deepEqual(errorInfo({}), [])
  assert.deepEqual(errorInfo({ error: { code: 'x y<script>' } }), ['xyscript'])
})

test('invité : caisse sans session, seule l’empreinte de la clé va à la base, la clé revient par Stripe', async () => {
  const seen: any[] = []
  const { post, calls } = fixture({
    bcr_photo_guest_checkout_v1: (b, h) => { seen.push({ b, key: h.get('apikey') }); return { ok: true, order_id: order, amount_cents: 700, currency: 'cad' } },
    bcr_photo_order_stripe_v1: () => ({ ok: true, order_id: order, buyer_id: null, account_id: 'acct_1TestPhoto00001', amount_cents: 700, fee_cents: 70, currency: 'cad' }),
    bcr_photo_order_session_v1: b => ({ ok: b.p_session === 'cs_test_guest' })
  }, { 'POST /v1/checkout/sessions': () => ({ id: 'cs_test_guest', url: 'https://checkout.stripe.com/c/pay/cs_test_guest' }) })
  const r = await post('bcr_photo_guest_checkout_v1', { p_media: media }, '')
  assert.equal(r.status, 200)
  assert.equal((await r.json()).url, 'https://checkout.stripe.com/c/pay/cs_test_guest')
  // La base reçoit l'empreinte par la clé serveur, jamais la clé.
  assert.equal(seen[0].key, env.secret)
  assert.match(seen[0].b.p_key_hash, /^[0-9a-f]{64}$/)
  const p = new URLSearchParams(calls.find(c => c.url.endsWith('/v1/checkout/sessions'))!.body)
  const back = new URL(p.get('success_url')!)
  assert.equal(back.origin + back.pathname, 'https://bcrapp.ca/photos/' + media)
  assert.equal(back.searchParams.get('achat'), 'ok')
  const key = back.searchParams.get('cle')!
  assert.match(key, /^[0-9a-f]{64}$/)
  assert.equal(createHash('sha256').update(key).digest('hex'), seen[0].b.p_key_hash)
  assert.ok(!calls.filter(c => c.url.includes('/rest/v1/')).some(c => c.body.includes(key)))
  assert.equal(p.get('payment_intent_data[application_fee_amount]'), '70')
  assert.equal(calls.find(c => c.url.endsWith('/v1/checkout/sessions'))!.headers.get('stripe-account'), 'acct_1TestPhoto00001')
})

test('invité : deux caisses ont deux clés, plafond et refus sans appel à Stripe', async () => {
  const hashes: string[] = []
  const { post, calls } = fixture({
    bcr_photo_guest_checkout_v1: b => { hashes.push(b.p_key_hash); return hashes.length === 1
      ? { ok: false, code: 'not_for_sale' } : { ok: false, code: 'rate_limited' } }
  })
  assert.equal((await post('bcr_photo_guest_checkout_v1', { p_media: media }, '')).status, 409)
  assert.equal((await post('bcr_photo_guest_checkout_v1', { p_media: media }, '')).status, 429)
  assert.notEqual(hashes[0], hashes[1])
  assert.equal((await post('bcr_photo_guest_checkout_v1', { p_media: 'x' }, '')).status, 400)
  assert.equal(calls.some(c => c.url.includes('api.stripe.com')), false)
})

test('CORS : le site BCR (origine de BCR_PUBLIC_URL) seulement', async () => {
  const { handle } = fixture({ bcr_photo_guest_checkout_v1: () => ({ ok: false, code: 'not_for_sale' }) })
  const pre = (origin: string) => handle(new Request('https://x.supabase.co/functions/v1/bcr-stripe/bcr_photo_guest_checkout_v1',
    { method: 'OPTIONS', headers: { origin } }))
  const ok = await pre('https://bcrapp.ca')
  assert.equal(ok.status, 204)
  assert.equal(ok.headers.get('access-control-allow-origin'), 'https://bcrapp.ca')
  assert.match(ok.headers.get('access-control-allow-headers')!, /authorization/)
  assert.equal((await pre('https://evil.example')).status, 403)
  const body = JSON.stringify({ p_media: media })
  const r = await handle(new Request('https://x.supabase.co/functions/v1/bcr-stripe/bcr_photo_guest_checkout_v1',
    { method: 'POST', headers: { origin: 'https://bcrapp.ca', 'content-type': 'application/json', 'content-length': String(body.length) }, body }))
  assert.equal(r.status, 409)
  assert.equal(r.headers.get('access-control-allow-origin'), 'https://bcrapp.ca')
  const other = createHandler({ ...env, origins: ['https://photos.example', 'http://insecure.example'] }, { fetch: fetch, now: () => NOW })
  const o = (origin: string) => other(new Request('https://x/functions/v1/bcr-stripe/x', { method: 'OPTIONS', headers: { origin } }))
  assert.equal((await o('https://photos.example')).status, 204)
  assert.equal((await o('http://insecure.example')).status, 403)
  assert.equal((await o('https://bcrapp.ca')).status, 403)
})

test('taxes de la commission (migration 56) : ajoutées à la part de BCR, jamais au prix de l\'acheteur', async () => {
  for (const [tax, fee] of [[undefined, '110'], [0, '110'], [17, '127']] as const) {
    const o = { ok: true, order_id: order, account_id: 'acct_1TestPhoto00001', amount_cents: 1000, fee_cents: 110, fee_tax_cents: tax, currency: 'cad' }
    const f = fixture({ bcr_photo_guest_checkout_v1: () => ({ ok: true, order_id: order }), bcr_photo_checkout_v1: () => ({ ok: true, order_id: order }),
      bcr_photo_order_stripe_v1: () => o, bcr_photo_order_session_v1: () => ({ ok: true }) },
      { 'POST /v1/checkout/sessions': () => ({ id: 'cs_test_taxes', url: 'https://checkout.stripe.com/c/x' }) })
    for (const route of ['bcr_photo_checkout_v1', 'bcr_photo_guest_checkout_v1'])
      assert.equal((await f.post(route, { p_media: media })).status, 200)
    const sent = f.calls.filter(c => c.url.endsWith('/v1/checkout/sessions')).map(c => new URLSearchParams(c.body))
    assert.equal(sent.length, 2)
    for (const p of sent) {
      assert.equal(p.get('payment_intent_data[application_fee_amount]'), fee)
      assert.equal(p.get('line_items[0][price_data][unit_amount]'), '1000')
    }
  }
})
