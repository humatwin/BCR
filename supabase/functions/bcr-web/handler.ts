// BCR Photos : vente des photos sans filigrane avec Stripe Connect (migration 47).
// Charges directes sur le compte Stripe du photographe : les frais Stripe, remboursements et litiges sont à sa charge
// (Accounts v2, fees_collector = losses_collector = 'stripe'). BCR prélève sa commission par application_fee_amount,
// plus la TPS et la TVQ de cette commission quand elles sont actives (migration 56).
// Les droits viennent des RPC appelées avec le JWT de l'utilisateur ; la clé serveur ne sert qu'aux RPC réservées.
// Aucune donnée de carte ne passe par BCR : le paiement se fait sur la page Checkout hébergée par Stripe.

export type Env = {
  base: string            // SUPABASE_URL
  publicKey: string       // clé publiable Supabase
  secret: string          // clé serveur Supabase
  stripeKey: string       // STRIPE_SECRET_KEY (sk_test_ partout ; sk_live_ seulement sur liveBase)
  webhookSecrets: string[] // STRIPE_WEBHOOK_SECRETS, séparées par des virgules (Connect v1 et événements v2)
  publicUrl: string       // BCR_PUBLIC_URL : pages de retour (défaut https://bcrapp.ca)
  allowedBases: string[]  // projets Supabase autorisés (staging et production)
  liveBase: string        // seul projet où une clé Stripe live est acceptée (production)
  origins?: string[]      // BCR_SITE_ORIGINS : sites web autorisés à appeler la fonction (CORS), défaut BCR_PUBLIC_URL
}
export type Deps = { fetch: typeof fetch, now: () => number, random?: (n: number) => Uint8Array }

export const STRIPE_VERSION = '2026-12-16.endive'
const STRIPE = 'https://api.stripe.com'
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i
const account = /^acct_[A-Za-z0-9]{8,64}$/
const TOLERANCE = 300 // secondes, comme les bibliothèques officielles de Stripe

const send = (data: object, status = 200) =>
  Response.json(data, { status, headers: { 'Cache-Control': 'private, no-store' } })
const error = (code: string, status = 400) => send({ ok: false, code }, status)

// Configuration sûre : bon projet, clés présentes, clé Stripe live seulement en production.
// Renvoie le nom des réglages fautifs, jamais leur valeur (journalisable sans risque).
export function problems(env: Env): string[] {
  const out: string[] = []
  if (!env.allowedBases.includes(env.base)) out.push('project')
  if (!env.publicKey) out.push('supabase_public_key')
  if (!env.secret) out.push('supabase_secret_key')
  if (/^(sk|rk)_live_/.test(env.stripeKey) && env.base !== env.liveBase) out.push('stripe_key_live')
  else if (!/^(sk|rk)_(test|live)_[A-Za-z0-9]+$/.test(env.stripeKey))
    out.push(env.stripeKey ? 'stripe_key_format' : 'stripe_key_missing')
  if (!env.webhookSecrets.length) out.push('webhook_secret_missing')
  else if (!env.webhookSecrets.every(s => /^whsec_[A-Za-z0-9+/=]+$/.test(s))) out.push('webhook_secret_format')
  if (!/^https:\/\/[a-z0-9.-]+(\/[A-Za-z0-9/_-]*)?$/.test(env.publicUrl)) out.push('public_url')
  return out
}
export const configured = (env: Env) => problems(env).length === 0

// Encodage application/x-www-form-urlencoded des objets imbriqués (API v1 de Stripe).
export function form(data: Record<string, unknown>, prefix = ''): string[] {
  const out: string[] = []
  for (const [k, v] of Object.entries(data)) {
    const key = prefix ? `${prefix}[${k}]` : k
    if (v === undefined || v === null) continue
    if (Array.isArray(v)) v.forEach((item, i) => {
      if (typeof item === 'object') out.push(...form(item as Record<string, unknown>, `${key}[${i}]`))
      else out.push(`${encodeURIComponent(`${key}[${i}]`)}=${encodeURIComponent(String(item))}`)
    })
    else if (typeof v === 'object') out.push(...form(v as Record<string, unknown>, key))
    else out.push(`${encodeURIComponent(key)}=${encodeURIComponent(String(v))}`)
  }
  return out
}

const hex = (b: ArrayBuffer) => [...new Uint8Array(b)].map(x => x.toString(16).padStart(2, '0')).join('')
function same(a: string, b: string) {
  if (a.length !== b.length) return false
  let d = 0
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return d === 0
}
// En-tête Stripe-Signature : t=<horodatage>,v1=<HMAC-SHA256 de "t.corps">, plusieurs v1 possibles.
export async function verify(body: string, header: string, secrets: string[], nowSeconds: number): Promise<boolean> {
  const parts = header.split(',').map(p => p.split('='))
  const t = Number(parts.find(([k]) => k === 't')?.[1])
  const signatures = parts.filter(([k]) => k === 'v1').map(([, v]) => v ?? '')
  if (!Number.isSafeInteger(t) || Math.abs(nowSeconds - t) > TOLERANCE || !signatures.length) return false
  for (const secret of secrets) {
    const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret),
      { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
    const expected = hex(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`${t}.${body}`)))
    if (signatures.some(s => same(s, expected))) return true
  }
  return false
}

// Lecture du compte v2 : prêt à encaisser si card_payments est actif.
export function accountState(a: any) {
  const caps = a?.configuration?.merchant?.capabilities ?? {}
  const due = a?.requirements?.summary?.minimum_deadline?.status
  return {
    charges: caps.card_payments?.status === 'active',
    payouts: caps.stripe_balance?.payouts?.status === 'active',
    requirements: ['currently_due', 'past_due', 'eventually_due'].includes(due) ? due : 'none'
  }
}

// Correspondance des événements Stripe (Connect, objets complets) vers l'état d'une commande.
export function orderEvent(e: any): null | { status: string, session?: string, intent?: string, amount?: number } {
  const o = e?.data?.object ?? {}
  switch (e?.type) {
    case 'checkout.session.completed':
      return o.payment_status === 'paid' ? { status: 'paid', session: o.id, intent: o.payment_intent, amount: o.amount_total } : null
    case 'checkout.session.async_payment_succeeded':
      return { status: 'paid', session: o.id, intent: o.payment_intent, amount: o.amount_total }
    case 'checkout.session.async_payment_failed': return { status: 'failed', session: o.id }
    case 'checkout.session.expired': return { status: 'expired', session: o.id }
    // Seul un remboursement total retire l'accès ; un remboursement partiel est un geste commercial.
    case 'charge.refunded':
      return o.amount_refunded >= o.amount ? { status: 'refunded', intent: o.payment_intent } : null
    case 'charge.dispute.created': return { status: 'disputed', intent: o.payment_intent }
    default: return null
  }
}

// Erreur Stripe journalisable : code et noms des champs fautifs (v1 : param ; v2 : liste de champs), jamais les messages.
export function errorInfo(body: any): string[] {
  const e = body?.error ?? {}
  const fields = Object.values(e).filter(Array.isArray).flat()
    .map((f: any) => f?.field ?? f?.name ?? f?.param ?? f?.path)
  return [e.code, e.param, ...fields].filter(x => typeof x === 'string')
    .map(x => x.replace(/[^A-Za-z0-9_.\[\]-]/g, '').slice(0, 80)).filter(Boolean).slice(0, 6)
}

export function createHandler(env: Env, given: Deps) {
  const deps = { random: (n: number) => crypto.getRandomValues(new Uint8Array(n)), ...given }
  function headers(admin: boolean, auth?: string) {
    const key = admin ? env.secret : env.publicKey
    const h = new Headers({ apikey: key, 'Content-Type': 'application/json' })
    if (auth) h.set('Authorization', auth)
    else if (key.startsWith('eyJ')) h.set('Authorization', 'Bearer ' + key)
    return h
  }
  async function rpc(name: string, params: object, auth?: string, admin = false) {
    const r = await deps.fetch(env.base + '/rest/v1/rpc/' + name,
      { method: 'POST', headers: headers(admin, auth), body: JSON.stringify(params) })
    if (!r.ok) throw Error('rpc:' + name + ':' + r.status)
    return await r.json()
  }
  // API Stripe. v2 en JSON, v1 en formulaire. Clé d'idempotence pour toute création.
  async function stripe(method: string, path: string, body?: Record<string, unknown>,
    opts: { connected?: string, idempotency?: string } = {}) {
    const h = new Headers({ Authorization: 'Bearer ' + env.stripeKey, 'Stripe-Version': STRIPE_VERSION })
    if (opts.connected) h.set('Stripe-Account', opts.connected)
    if (opts.idempotency) h.set('Idempotency-Key', opts.idempotency)
    let payload: string | undefined
    if (body && path.startsWith('/v2/')) { h.set('Content-Type', 'application/json'); payload = JSON.stringify(body) }
    else if (body) { h.set('Content-Type', 'application/x-www-form-urlencoded'); payload = form(body).join('&') }
    const r = await deps.fetch(STRIPE + path, { method, headers: h, body: payload })
    if (!r.ok) {
      // Seuls le code et le nom du paramètre fautif sont gardés : jamais le message ni le corps complet.
      throw Error(['stripe', r.status, ...errorInfo(await r.json().catch(() => ({})))].join(':'))
    }
    return await r.json()
  }
  async function sync(id: string) {
    const a = await stripe('GET', `/v2/core/accounts/${id}?include=configuration.merchant&include=requirements`)
    const s = accountState(a)
    await rpc('bcr_stripe_account_sync_v1', { p_account: id, p_charges: s.charges, p_payouts: s.payouts,
      p_requirements: s.requirements }, undefined, true)
  }

  // Photographe : créer au besoin son compte Stripe, puis un lien d'inscription hébergé par Stripe (usage unique).
  async function onboard(auth: string) {
    const me = await rpc('bcr_stripe_account_v1', {}, auth)
    if (!me.ok) return send(me, 403)
    if (!me.sales_open) return error('sales_closed', 403)
    let id: string | null = (await rpc('bcr_stripe_account_get_v1', { p_user: me.user_id }, undefined, true)).account_id
    if (!id) {
      const created = await stripe('POST', '/v2/core/accounts', {
        dashboard: 'full',
        identity: { country: 'ca' },
        configuration: { merchant: { capabilities: { card_payments: { requested: true } } } },
        defaults: { currency: 'cad', locales: ['fr-CA', 'en-CA'],
          responsibilities: { fees_collector: 'stripe', losses_collector: 'stripe' } },
        metadata: { bcr_user: me.user_id }
      }, { idempotency: 'bcr-account-' + me.user_id })
      if (!account.test(created?.id ?? '')) throw Error('account')
      const saved = await rpc('bcr_stripe_account_save_v1', { p_user: me.user_id, p_account: created.id }, undefined, true)
      if (!saved.ok) return send(saved, 403)
      id = saved.account_id
    }
    // Stripe déduit les informations à demander des configurations du compte (2026-12-16 refuse `configurations` ici).
    const link = await stripe('POST', '/v2/core/account_links', {
      account: id,
      use_case: { type: 'account_onboarding', account_onboarding: {
        return_url: env.publicUrl + '/photographe/stripe/retour',
        refresh_url: env.publicUrl + '/photographe/stripe/relancer' } }
    })
    if (typeof link?.url !== 'string' || !link.url.startsWith('https://')) throw Error('link')
    return send({ ok: true, url: link.url, expires_at: link.expires_at })
  }

  // Photographe de retour de Stripe : relire l'état du compte (le retour n'indique pas que tout est fourni).
  async function status(auth: string) {
    const me = await rpc('bcr_stripe_account_v1', {}, auth)
    if (!me.ok) return send(me, 403)
    const id = (await rpc('bcr_stripe_account_get_v1', { p_user: me.user_id }, undefined, true)).account_id
    if (id) await sync(id)
    const fresh = await rpc('bcr_stripe_account_v1', {}, auth)
    return send({ ...fresh, dashboard_url: fresh.connected ? 'https://dashboard.stripe.com/' : null })
  }

  // Acheteur : commande en base, puis session Checkout sur le compte du photographe.
  async function checkout(req: Request, auth: string) {
    const { p_media, price_cents } = await req.json()
    if (typeof p_media !== 'string' || !uuid.test(p_media)) return error('invalid_input')
    const order = await rpc('bcr_photo_checkout_v1', { p_media }, auth)
    if (!order.ok) return send(order, order.code === 'session_required' ? 401 : 409)
    const o = await rpc('bcr_photo_order_stripe_v1', { p_order: order.order_id }, undefined, true)
    if (!o.ok || !account.test(o.account_id)) throw Error('order')
    if (price_cents !== o.amount_cents) return error('price_changed', 409)
    const back = `${env.publicUrl}/photos/${p_media}`
    const session = await stripe('POST', '/v1/checkout/sessions', {
      mode: 'payment',
      client_reference_id: o.order_id,
      line_items: [{ quantity: 1, price_data: { currency: o.currency, unit_amount: o.amount_cents,
        product_data: { name: 'Photo BCR sans filigrane', description: 'Téléchargement numérique, usage personnel.' } } }],
      payment_intent_data: { application_fee_amount: o.fee_cents + (o.fee_tax_cents ?? 0), metadata: { bcr_order: o.order_id } },
      metadata: { bcr_order: o.order_id },
      expires_at: Math.floor(deps.now() / 1000) + 30 * 60,
      success_url: `${back}?achat=ok&session_id={CHECKOUT_SESSION_ID}`,
      cancel_url: `${back}?achat=annule`
    }, { connected: o.account_id, idempotency: 'bcr-order-' + o.order_id })
    if (!/^cs_/.test(session?.id ?? '') || typeof session.url !== 'string') throw Error('session')
    const linked = await rpc('bcr_photo_order_session_v1', { p_order: o.order_id, p_session: session.id }, undefined, true)
    if (!linked.ok) throw Error('session_link')
    return send({ ok: true, url: session.url, order_id: o.order_id })
  }

  // Invité (migration 50) : sans compte. Une clé aléatoire de 256 bits devient son droit de téléchargement.
  // La base n'en garde que l'empreinte ; la clé revient à l'acheteur dans l'adresse de retour de Stripe.
  async function guestCheckout(req: Request) {
    const { p_media } = await req.json()
    if (typeof p_media !== 'string' || !uuid.test(p_media)) return error('invalid_input')
    const key = hex(deps.random(32).buffer as ArrayBuffer)
    const hash = hex(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(key)))
    const order = await rpc('bcr_photo_guest_checkout_v1', { p_media, p_key_hash: hash }, undefined, true)
    if (!order.ok) return send(order, order.code === 'rate_limited' ? 429 : 409)
    const o = await rpc('bcr_photo_order_stripe_v1', { p_order: order.order_id }, undefined, true)
    if (!o.ok || !account.test(o.account_id)) throw Error('order')
    const back = `${env.publicUrl}/photos/${p_media}`
    const session = await stripe('POST', '/v1/checkout/sessions', {
      mode: 'payment',
      client_reference_id: o.order_id,
      line_items: [{ quantity: 1, price_data: { currency: o.currency, unit_amount: o.amount_cents,
        product_data: { name: 'Photo BCR sans filigrane', description: 'Téléchargement numérique, usage personnel.' } } }],
      payment_intent_data: { application_fee_amount: o.fee_cents + (o.fee_tax_cents ?? 0), metadata: { bcr_order: o.order_id } },
      metadata: { bcr_order: o.order_id },
      expires_at: Math.floor(deps.now() / 1000) + 30 * 60,
      success_url: `${back}?achat=ok&cle=${key}`,
      cancel_url: `${back}?achat=annule`
    }, { connected: o.account_id, idempotency: 'bcr-order-' + o.order_id })
    if (!/^cs_/.test(session?.id ?? '') || typeof session.url !== 'string') throw Error('session')
    const linked = await rpc('bcr_photo_order_session_v1', { p_order: o.order_id, p_session: session.id }, undefined, true)
    if (!linked.ok) throw Error('session_link')
    return send({ ok: true, url: session.url, order_id: o.order_id })
  }

  // Webhook : signature vérifiée sur le corps brut, puis traitement idempotent en base.
  async function webhook(req: Request) {
    const body = await req.text()
    if (body.length > 512 * 1024) return error('invalid_input', 413)
    if (!await verify(body, req.headers.get('stripe-signature') ?? '', env.webhookSecrets, Math.floor(deps.now() / 1000)))
      return error('signature', 400)
    const e = JSON.parse(body)
    // Événements v2 « légers » : seul l'identifiant du compte est fourni, l'état est relu chez Stripe.
    if (e?.object === 'v2.core.event') {
      const id = e.related_object?.type === 'v2.core.account' ? e.related_object.id : null
      if (account.test(id ?? '')) await sync(id)
      return send({ ok: true })
    }
    const change = orderEvent(e)
    if (!change || !account.test(e.account ?? '')) return send({ ok: true, ignored: true })
    const result = await rpc('bcr_stripe_event_v1', { p_event: e.id, p_type: e.type, p_status: change.status,
      p_account: e.account, p_session: change.session ?? null, p_intent: change.intent ?? null,
      p_amount: change.amount ?? null }, undefined, true)
    if (!result.ok) throw Error('event')
    if (result.refund_needed) console.warn(JSON.stringify({ event: 'bcr.stripe.double_payment', order: result.order_id }))
    return send({ ok: true })
  }

  // CORS : seuls les sites listés (le site BCR Photos) peuvent appeler la fonction depuis un navigateur.
  // Le webhook de Stripe et l'app iPhone n'en ont pas besoin.
  const origins = new Set((env.origins ?? [new URL(env.publicUrl).origin]).filter(o => /^https:\/\/[a-z0-9.-]+$/.test(o)))
  function cors(req: Request): Record<string, string> | null {
    const origin = req.headers.get('origin')
    if (!origin || !origins.has(origin)) return null
    return { 'Access-Control-Allow-Origin': origin, 'Vary': 'Origin', 'Access-Control-Allow-Methods': 'POST, OPTIONS',
      'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info', 'Access-Control-Max-Age': '600' }
  }
  return async function handle(req: Request): Promise<Response> {
    const allow = cors(req)
    if (req.method === 'OPTIONS') return new Response(null, { status: allow ? 204 : 403, headers: allow ?? {} })
    const response = await route(req)
    if (allow) for (const [k, v] of Object.entries(allow)) response.headers.set(k, v)
    return response
  }

  async function route(req: Request): Promise<Response> {
    const name = new URL(req.url).pathname.split('/').pop()
    const wrong = problems(env)
    if (wrong.length) {
      console.warn(JSON.stringify({ event: 'bcr.stripe.configuration', missing: wrong }))
      return error('configuration', 503)
    }
    if (req.method !== 'POST') return error('invalid_input', 405)
    try {
      if (name === 'webhook') return await webhook(req)
      const size = Number(req.headers.get('content-length') ?? '0')
      if (size > 2048) return error('invalid_input', 413)
      if (name === 'bcr_photo_guest_checkout_v1') return await guestCheckout(req)
      const auth = req.headers.get('authorization') ?? ''
      if (!/^Bearer eyJ[^\s]+$/i.test(auth)) return error('session_required', 401)
      if (name === 'bcr_stripe_onboard_v1') return await onboard(auth)
      if (name === 'bcr_stripe_status_v1') return await status(auth)
      if (name === 'bcr_photo_checkout_v1') return await checkout(req, auth)
      return error('invalid_input', 404)
    } catch (e) {
      const reason = String((e as Error)?.message ?? '')
      if (reason.endsWith(':401')) return error('session_required', 401)
      // Jamais de secret ni de corps de réponse Stripe dans les journaux : seulement l'étape et le statut.
      console.warn(/^(rpc:[a-z0-9_]+:[0-9]+|stripe:[0-9]+(:[A-Za-z0-9_.[\]-]{1,80}){0,6})$/.test(reason) ? reason : 'payment_error')
      return error('payment_unavailable', 503)
    }
  }
}
