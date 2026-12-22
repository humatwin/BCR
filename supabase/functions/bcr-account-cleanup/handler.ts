// Suite de la suppression d'un compte (migration 52) : efface les fichiers par l'API Storage et arrête
// l'abonnement mensuel BCR Photos chez Stripe. Réveillée par pg_cron quand la file n'est pas vide.
// L'appel ne porte ni paramètre ni droit : la file est relue avec la clé serveur, et une tâche en cours est
// réservée en base. Un appel inutile ne fait donc rien. Une tâche en échec reste en file et sera reprise.
export type Env = { base: string, secret: string, stripeKey: string, allowedBases: string[], liveBase: string }
type Task = { id: number, kind: string, bucket: string, target: string }

export const STRIPE_VERSION = '2026-12-16.endive'
const buckets = ['bcr-avatars', 'bcr-originals', 'bcr-previews']
const send = (data: object, status = 200) =>
  Response.json(data, { status, headers: { 'Cache-Control': 'private, no-store' } })

export function createHandler(env: Env, http: typeof fetch) {
  function headers() {
    const h = new Headers({ apikey: env.secret, 'Content-Type': 'application/json' })
    if (env.secret.startsWith('eyJ')) h.set('Authorization', 'Bearer ' + env.secret)
    return h
  }
  async function rpc(name: string, params: object) {
    const r = await http(env.base + '/rest/v1/rpc/' + name, { method: 'POST', headers: headers(), body: JSON.stringify(params) })
    if (!r.ok) throw Error('rpc:' + r.status)
    const data = await r.json()
    if (!data.ok) throw Error('rpc:refused')
    return data
  }
  async function stripe(method: string, path: string) {
    const r = await http('https://api.stripe.com/v1/' + path, { method,
      headers: { Authorization: 'Bearer ' + env.stripeKey, 'Stripe-Version': STRIPE_VERSION } })
    if (!r.ok) throw Error('stripe:' + r.status)
    return await r.json()
  }
  // Une session inconnue de Stripe est un échec, jamais une réussite : la personne pourrait encore être facturée.
  async function stopPlan(checkout: string) {
    const live = /^(sk|rk)_live_/.test(env.stripeKey)
    if (!/^(sk|rk)_(test|live)_[A-Za-z0-9]+$/.test(env.stripeKey)) throw Error('stripe:key')
    if (live && env.base !== env.liveBase) throw Error('stripe:live_key')
    if (!(live ? /^cs_live_[A-Za-z0-9]+$/ : /^cs_test_[A-Za-z0-9]+$/).test(checkout)) throw Error('stripe:mode')
    const s = await stripe('GET', 'checkout/sessions/' + checkout + '?expand[]=subscription')
    if (s.mode !== 'subscription') throw Error('stripe:session')
    if (s.status === 'open') { await stripe('POST', 'checkout/sessions/' + checkout + '/expire'); return }
    const sub = s.subscription
    if (!sub) { if (s.status === 'expired') return; throw Error('stripe:pending') }
    if (sub.metadata?.product !== 'bcr_photo_monthly' || !/^sub_[A-Za-z0-9]+$/.test(sub.id)) throw Error('stripe:subscription')
    if (['canceled', 'incomplete_expired'].includes(sub.status)) return
    await stripe('DELETE', 'subscriptions/' + sub.id)
  }

  return async function handle(req: Request): Promise<Response> {
    if (!env.allowedBases.includes(env.base) || !env.secret) return send({ ok: false, code: 'configuration' }, 503)
    if (req.method !== 'POST') return send({ ok: false, code: 'invalid_input' }, 405)
    try {
      const items: Task[] = (await rpc('bcr_account_cleanup_claim_v1', {})).items
      const done: number[] = []
      const attempt = async (tasks: Task[], work: () => Promise<unknown>) => {
        try { await work(); done.push(...tasks.map(t => t.id)) }
        catch (e) {
          // Étape et statut seulement : ni chemin, ni identifiant, ni message du fournisseur.
          const reason = String((e as Error)?.message ?? '')
          console.warn(JSON.stringify({ event: 'bcr.account.cleanup_failed', kind: tasks[0].kind, tasks: tasks.length,
            reason: /^(storage|stripe):[a-z0-9_]+$/.test(reason) ? reason : 'error' }))
        }
      }
      for (const bucket of buckets) {
        const files = items.filter(t => t.kind === 'file' && t.bucket === bucket)
        if (files.length) await attempt(files, async () => {
          const r = await http(env.base + '/storage/v1/object/' + bucket, { method: 'DELETE', headers: headers(),
            body: JSON.stringify({ prefixes: files.map(t => t.target) }) })
          if (!r.ok) throw Error('storage:' + r.status)
        })
      }
      for (const t of items.filter(t => t.kind === 'subscription')) await attempt([t], () => stopPlan(t.target))
      const count = done.length ? (await rpc('bcr_account_cleanup_done_v1', { p_ids: done })).done : 0
      return send({ ok: true, claimed: items.length, done: count })
    } catch {
      return send({ ok: false, code: 'cleanup_unavailable' }, 503)
    }
  }
}
