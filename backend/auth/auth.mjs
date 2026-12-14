import { createClient } from '@supabase/supabase-js'

// Adaptateur serveur. Un stockage protégé et isolé par appareil, jamais un client global.
// L'appelant ne doit ni journaliser le stockage ni envoyer le vérificateur PKCE au navigateur.
const messages = {
  invalid_input: ['Vérifie les champs fournis.', 'Check the fields provided.'],
  guardian_required: ['Passe par un parent ou tuteur vérifié.', 'Continue with a verified parent or guardian.'],
  invalid_credentials: ['Connexion refusée. Vérifie tes renseignements.', 'Sign-in failed. Check your credentials.'],
  email_not_confirmed: ['Confirme ton courriel avant de continuer.', 'Confirm your email before continuing.'],
  weak_password: ['Choisis un mot de passe plus long et unique.', 'Choose a longer, unique password.'],
  rate_limited: ['Trop de demandes. Réessaie plus tard.', 'Too many requests. Try again later.'],
  captcha_failed: ['Vérifie le contrôle antirobot.', 'Check the anti-bot challenge.'],
  session_required: ['Reconnecte-toi pour continuer.', 'Sign in again to continue.'],
  auth_unavailable: ['Authentification indisponible. Réessaie plus tard.', 'Authentication unavailable. Try again later.']
}
const provinces = new Set('AB BC MB NB NL NS NT NU ON PE QC SK YT'.split(' '))
const text = value => typeof value === 'string' && value.trim().length > 0
const emailOK = value => text(value) && value.length <= 254 && /^[^\s@]+@[^\s@]+$/.test(value)
const passwordOK = value => text(value) && [...value].length >= 12 && Buffer.byteLength(value) <= 72

function failure(code) {
  const [fr, en] = messages[code]
  return { ok: false, code, message: { fr, en } }
}

function preflight(input) {
  const { age, province, locale, understood } = input ?? {}
  if (!Number.isInteger(age) || age < 0 || age > 120 || !provinces.has(province) ||
      !['fr', 'en'].includes(locale)) return failure('invalid_input')
  if (age < 14 || understood !== true) return failure('guardian_required')
}

// URL de retour fixe issue de la configuration de confiance, jamais d'un paramètre de requête.
export function createBcrAuth({ storage, env = process.env, transport = fetch, log = () => {} }) {
  const { BCR_SUPABASE_URL: url, BCR_PUBLISHABLE_KEY: key, BCR_AUTH_CALLBACK: callback } = env
  if (!text(url) || !text(key) || !key.startsWith('sb_publishable_') || !text(callback) ||
      !['getItem','setItem','removeItem'].every(k => typeof storage?.[k] === 'function')) {
    throw new Error('Configuration Auth ou stockage privé incomplet')
  }
  for (const value of [url, callback]) {
    const target = new URL(value)
    if (target.protocol !== 'https:' || target.username || target.password || target.hash || target.search)
      throw new Error('Adresse Auth HTTPS fixe requise')
  }
  const client = createClient(url, key, {
    global: { fetch: transport },
    auth: { storage, persistSession: true, flowType: 'pkce', autoRefreshToken: false, detectSessionInUrl: false }
  })
  const auth = client.auth
  // Ne pas relayer les erreurs brutes du fournisseur, les JWT ou les données de profil.
  async function run(action, operation) {
    let result
    try {
      const { data, error } = await operation()
      if (error) {
        let code = error.code
        if (error.status === 429 || code === 'over_email_send_rate_limit') code = 'rate_limited'
        if (['session_not_found','refresh_token_not_found','bad_code_verifier','flow_state_expired'].includes(code))
          code = 'session_required'
        if (['signup','recover'].includes(action) && ['user_already_exists','email_exists','user_not_found'].includes(code))
          result = { ok: true, state: 'check_email' }
        else result = failure(Object.hasOwn(messages, code) ? code : 'auth_unavailable')
      } else if (['signup','recover'].includes(action)) {
        // Refuser un déploiement où la confirmation de l'adresse est désactivée.
        if (data?.session) {
          await auth.signOut({ scope: 'local' })
          result = failure('auth_unavailable')
        } else result = { ok: true, state: 'check_email' }
      } else if (action === 'oauth') {
        result = data?.url ? { ok: true, url: data.url } : failure('auth_unavailable')
      } else if (['login','exchange','refresh'].includes(action)) {
        result = data?.session ? { ok: true, state: 'signed_in' } : failure('session_required')
      } else if (action.startsWith('bcr_')) {
        result = typeof data?.ok === 'boolean' ? data : failure('auth_unavailable')
      } else result = { ok: true }
    } catch {
      result = failure('auth_unavailable')
    }
    log({ event: 'bcr.auth', action, ok: result.ok, code: result.code })
    return result
  }
  const rpc = (name, args = {}) => run(name, () => client.rpc(name, args))
  return {
    // Utiliser une instance vierge pour un invité. Aucune session anonyme Supabase.
    guest: () => ({ ok: true, state: 'guest', roles: [] }),
    async signUp({ email, password, eligibility, captchaToken } = {}) {
      const denied = preflight(eligibility)
      if (denied) return denied
      if (!emailOK(email)) return failure('invalid_input')
      if (!passwordOK(password)) return failure('weak_password')
      return run('signup', () => auth.signUp({
        email, password, options: { emailRedirectTo: callback, captchaToken }
      }))
    },
    async login({ email, password, captchaToken } = {}) {
      if (!emailOK(email) || !text(password)) return failure('invalid_input')
      return run('login', () => auth.signInWithPassword({ email, password, options: { captchaToken } }))
    },
    async oauth(provider, eligibility) {
      const denied = preflight(eligibility)
      if (denied) return denied
      if (!['apple', 'google'].includes(provider)) return failure('invalid_input')
      return run('oauth', () => auth.signInWithOAuth({
        provider, options: { redirectTo: callback, skipBrowserRedirect: true }
      }))
    },
    async exchange(code) {
      if (!text(code)) return failure('invalid_input')
      return run('exchange', () => auth.exchangeCodeForSession(code))
    },
    async recover(email, captchaToken) {
      if (!emailOK(email)) return failure('invalid_input')
      return run('recover', () => auth.resetPasswordForEmail(email, { redirectTo: callback, captchaToken }))
    },
    async updatePassword(password, nonce) {
      if (!passwordOK(password)) return failure('weak_password')
      return run('password', () => auth.updateUser({ password, ...(nonce ? { nonce } : {}) }))
    },
    reauthenticate: () => run('reauthenticate', () => auth.reauthenticate()),
    refresh: () => run('refresh', () => auth.refreshSession()),
    async logout(scope = 'local') {
      if (!['local','others','global'].includes(scope)) return failure('invalid_input')
      return run('logout', () => auth.signOut({ scope }))
    },
    me: () => rpc('bcr_me_v1'),
    roles: () => rpc('bcr_roles_v1'),
    async onboard(roles, eligibility) {
      const denied = preflight(eligibility)
      if (denied) return denied
      if (!Array.isArray(roles) || roles.length > 3) return failure('invalid_input')
      const { locale, age, province, understood } = eligibility
      return rpc('bcr_onboard_v1', {
        p_roles: roles, p_locale: locale, p_age: age, p_province: province, p_understood: understood
      })
    },
    addRole: role => rpc('bcr_add_role_v1', { p_role: role }),
    switchRole: role => rpc('bcr_switch_role_v1', { p_role: role }),
    contract: () => rpc('bcr_contract_v1'),
    async acceptContract(version, checked) {
      if (!text(version) || typeof checked !== 'boolean') return failure('invalid_input')
      return rpc('bcr_accept_contract_v1', { p_version: version, p_checked: checked })
    }
  }
}
