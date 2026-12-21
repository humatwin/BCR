// Échange d'un code de passage app → site BCR Photos contre une connexion (migration 50).
// Le site envoie le code reçu dans le fragment de son adresse. La fonction consomme le code
// (bcr_web_handoff_redeem_v1, rôle service), puis demande à Supabase Auth un lien de connexion
// sans envoi de courriel (admin generate_link) et ne renvoie que son empreinte (hashed_token).
// Le site l'échange aussitôt contre une session avec verifyOtp. Rien n'est journalisé.

export type Env = {
  base: string        // SUPABASE_URL
  allowedBase: string // seul projet accepté : staging
  secret: string      // clé serveur Supabase
  origins: string[]   // sites autorisés (CORS)
}
type Deps = { fetch: typeof fetch }

const json = (body: unknown, status: number, headers: Headers) => {
  headers.set('Content-Type', 'application/json')
  return new Response(JSON.stringify(body), { status, headers })
}

export const validCode = (v: unknown): v is string => typeof v === 'string' && /^[0-9a-f]{64}$/.test(v)

export function createHandler(env: Env, deps: Deps) {
  const origins = new Set(env.origins.filter(o => /^https:\/\/[a-z0-9.-]+$/.test(o)))
  return async (req: Request): Promise<Response> => {
    const origin = req.headers.get('origin') ?? ''
    const headers = new Headers({ 'Cache-Control': 'no-store', 'Vary': 'Origin', 'X-Content-Type-Options': 'nosniff' })
    // Seul le site BCR Photos peut échanger un code depuis un navigateur.
    if (!origins.has(origin)) return json({ ok: false, code: 'origin' }, 403, headers)
    headers.set('Access-Control-Allow-Origin', origin)
    headers.set('Access-Control-Allow-Methods', 'POST, OPTIONS')
    headers.set('Access-Control-Allow-Headers', 'apikey, content-type, x-client-info')
    headers.set('Access-Control-Max-Age', '600')
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers })
    if (req.method !== 'POST') return json({ ok: false, code: 'invalid_input' }, 405, headers)
    if (env.base !== env.allowedBase || !env.secret) return json({ ok: false, code: 'configuration' }, 503, headers)
    if (!req.headers.get('content-type')?.startsWith('application/json')) return json({ ok: false, code: 'invalid_input' }, 400, headers)
    const raw = await req.text()
    if (raw.length > 512) return json({ ok: false, code: 'invalid_input' }, 413, headers)
    let code: unknown
    try { code = JSON.parse(raw)?.code } catch { return json({ ok: false, code: 'invalid_input' }, 400, headers) }
    if (!validCode(code)) return json({ ok: false, code: 'handoff_invalid' }, 400, headers)

    const admin = { apikey: env.secret, Authorization: 'Bearer ' + env.secret, 'Content-Type': 'application/json' }
    try {
      const r = await deps.fetch(env.base + '/rest/v1/rpc/bcr_web_handoff_redeem_v1',
        { method: 'POST', headers: admin, body: JSON.stringify({ p_code: code }), redirect: 'error' })
      const who = await r.json().catch(() => null)
      if (!r.ok) return json({ ok: false, code: 'unavailable' }, 503, headers)
      if (!who?.ok || typeof who.email !== 'string') return json({ ok: false, code: who?.code === 'role_denied' ? 'role_denied' : 'handoff_invalid' }, 400, headers)

      const link = await deps.fetch(env.base + '/auth/v1/admin/generate_link',
        { method: 'POST', headers: admin, body: JSON.stringify({ type: 'magiclink', email: who.email }), redirect: 'error' })
      const out = await link.json().catch(() => null)
      const hash = out?.hashed_token ?? out?.properties?.hashed_token
      // Le lien doit viser le compte du code, jamais un autre.
      const user = out?.id ?? out?.user?.id
      if (!link.ok || typeof hash !== 'string' || !/^[0-9a-f]{20,128}$/i.test(hash) || user !== who.user_id)
        return json({ ok: false, code: 'unavailable' }, 503, headers)
      // Compte non confirmé : Supabase renvoie un lien d'inscription, que verifyOtp accepte aussi.
      const type = out?.verification_type === 'signup' ? 'signup' : 'magiclink'
      return json({ ok: true, token_hash: hash, type }, 200, headers)
    } catch {
      return json({ ok: false, code: 'unavailable' }, 503, headers)
    }
  }
}
