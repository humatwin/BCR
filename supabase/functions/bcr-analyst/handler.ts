// Achats Analyste de l'app iPhone (migration 54). Contrat dans docs/abonnements-analyste.md.
// L'app appelle v1/access, v1/consume et v1/transaction avec le jeton du compte ; Apple appelle v1/notifications.
// Un achat n'est inscrit qu'après vérification de la signature d'Apple. Aucun reçu ni jeton n'est journalisé.

/** Champs lus dans une transaction StoreKit déjà vérifiée. Dates en millisecondes. */
export type Transaction = {
  transactionId?: string; productId?: string; appAccountToken?: string; type?: string; quantity?: number
  inAppOwnershipType?: string; environment?: string; purchaseDate?: number; expiresDate?: number
  signedDate?: number; revocationDate?: number; isUpgraded?: boolean
}
export type Verifier = {
  /** Lève Refusal(422) si la signature est mauvaise, Refusal(503) si la vérification est à reprendre. */
  transaction(jws: string): Promise<Transaction>
  notification(jws: string): Promise<{ data?: { signedTransactionInfo?: string } }>
}
export type Env = { base: string; publicKey: string; secret: string; allowedBases: string[] }

export class Refusal extends Error {
  status: number
  constructor(status: number) { super('refused'); this.status = status }
}

const products: Record<string, string> = {
  'ca.bcrapp.analyst.single': 'Consumable',
  'ca.bcrapp.premium.monthly': 'Auto-Renewable Subscription',
  'ca.bcrapp.coach.monthly': 'Auto-Renewable Subscription'
}
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i
const statuses: Record<string, number> = { session_required: 401, onboarding_required: 403, exhausted: 409, invalid_input: 400 }
const send = (body: unknown, status = 200) => Response.json(body, { status,
  headers: { 'cache-control': 'no-store', 'x-content-type-options': 'nosniff', 'referrer-policy': 'no-referrer' } })

export function createHandler(env: Env, verifier: Verifier, http: typeof fetch) {
  async function rpc(name: string, body: object, headers: Record<string, string>) {
    const r = await http(env.base + '/rest/v1/rpc/' + name, { method: 'POST', redirect: 'error',
      headers: { ...headers, 'content-type': 'application/json' }, body: JSON.stringify(body), signal: AbortSignal.timeout(8000) })
    if (!r.ok) { await r.body?.cancel(); throw new Refusal(r.status === 401 || r.status === 403 ? 401 : 503) }
    return await r.json()
  }
  // La session, le compte confirmé et l'inscription sont vérifiés par la base, jamais par le contenu du jeton.
  async function wallet(authorization: string, body = {}) {
    const state = await rpc('bcr_analyst_wallet_v1', body, { apikey: env.publicKey, authorization })
    if (state?.ok !== true) throw new Refusal(statuses[state?.code] ?? 503)
    return state
  }
  /** Renvoie faux si le compte de l'achat n'existe plus. */
  async function record(tx: Transaction): Promise<boolean> {
    const type = products[tx.productId ?? ''], subscription = type === 'Auto-Renewable Subscription'
    const date = (v: unknown) => Number.isSafeInteger(v)
    if (!type || tx.type !== type || tx.quantity !== 1 || tx.inAppOwnershipType !== 'PURCHASED' ||
      !uuid.test(tx.appAccountToken ?? '') || !/^[0-9]{1,40}$/.test(tx.transactionId ?? '') ||
      !date(tx.purchaseDate) || !date(tx.signedDate) || (subscription && !(date(tx.expiresDate) && tx.expiresDate! > tx.purchaseDate!)))
      throw new Refusal(400)
    // Clés « sb_secret_… » : en-tête apikey seulement. L'ancienne clé service_role est un JWT et va aussi en Bearer.
    const headers: Record<string, string> = { apikey: env.secret }
    if (!env.secret.startsWith('sb_')) headers.authorization = 'Bearer ' + env.secret
    const result = await rpc('bcr_analyst_record_v1', { p_tx: {
      transactionId: tx.transactionId, productId: tx.productId, appAccountToken: tx.appAccountToken, environment: tx.environment,
      purchaseDate: tx.purchaseDate, signedDate: tx.signedDate, expiresDate: subscription ? tx.expiresDate : null,
      revoked: tx.revocationDate != null || tx.isUpgraded === true
    } }, headers)
    if (result?.ok === true) return true
    if (result?.code === 'unknown_account') return false
    throw new Refusal(403)
  }

  return async function handle(req: Request): Promise<Response> {
    try {
      if (!env.allowedBases.includes(env.base) || !env.secret || !env.publicKey) throw new Refusal(503)
      const route = new URL(req.url).pathname.match(/\/v1\/(access|consume|transaction|notifications)$/)?.[1]
      if (!route || req.method !== 'POST') throw new Refusal(404)
      const authorization = req.headers.get('authorization') ?? ''
      if (route !== 'notifications' && !/^Bearer [A-Za-z0-9._-]+$/.test(authorization)) throw new Refusal(401)
      const limit = 131072
      if (Number(req.headers.get('content-length') ?? 0) > limit) throw new Refusal(413)
      const raw = await req.text()
      if (raw.length > limit) throw new Refusal(413)
      let body
      try { body = JSON.parse(raw) } catch { throw new Refusal(400) }
      if (!body || typeof body !== 'object' || Array.isArray(body)) throw new Refusal(400)

      if (route === 'access') return send(await wallet(authorization))
      if (route === 'consume') {
        if (typeof body.report !== 'string' || !uuid.test(body.report)) throw new Refusal(400)
        return send(await wallet(authorization, { p_report: body.report, p_source: body.source ?? null }))
      }
      if (route === 'transaction') {
        if (typeof body.transaction !== 'string') throw new Refusal(400)
        const { token } = await wallet(authorization)
        const tx = await verifier.transaction(body.transaction)
        if (tx.appAccountToken?.toLowerCase() !== token || !await record(tx)) throw new Refusal(403)
        return send(await wallet(authorization))
      }
      if (typeof body.signedPayload !== 'string') throw new Refusal(400)
      const signed = (await verifier.notification(body.signedPayload)).data?.signedTransactionInfo
      if (!signed) return send({ ok: true })
      const tx = await verifier.transaction(signed)
      // Achat sans compte BCR (code promo, compte supprimé) : rien à inscrire, et Apple ne doit pas insister.
      if (!tx.appAccountToken || !await record(tx))
        console.warn(JSON.stringify({ event: 'bcr.analyst.orphan_purchase', product: products[tx.productId ?? ''] ? tx.productId : 'autre' }))
      return send({ ok: true })
    } catch (e) {
      const status = e instanceof Refusal ? e.status : 503
      if (status >= 500) console.error(JSON.stringify({ event: 'bcr.analyst.unavailable' }))
      return send({ ok: false }, status)
    }
  }
}
