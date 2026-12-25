import test from 'node:test'
import { readFile } from 'node:fs/promises'
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { createBcrAuth } from './auth.mjs'

// Aucun accès réseau. Le SDK réel utilise exclusivement ce transport de test.
const env = {
  BCR_SUPABASE_URL: 'https://test.example.invalid',
  BCR_PUBLISHABLE_KEY: 'sb_publishable_fixture',
  BCR_AUTH_CALLBACK: 'https://app.example.invalid/auth/return'
}
const eligibility = { locale: 'fr', province: 'QC', age: 18, understood: true }
const credentials = { email: 'user@example.invalid', password: 'test-only-fixture', eligibility }
const user = { id: '00000000-0000-4000-a000-000000000009', email: credentials.email }
function fixture(status = 200, errorCode = '') {
  const calls = [], logs = [], vault = new Map()
  const storage = {
    getItem: k => vault.get(k) ?? null,
    setItem: (k,v) => vault.set(k,v),
    removeItem: k => vault.delete(k)
  }
  const transport = async (input, init) => {
    const req = new Request(input, init)
    const url = new URL(req.url)
    const body = JSON.parse((await req.text()) || '{}')
    calls.push({ url, body, method: req.method })
    if (status !== 200) return Response.json({ code: errorCode, message: 'private provider details' },
      { status, headers: { 'X-Supabase-Api-Version': '2024-01-01' } })
    if (url.pathname.endsWith('/token')) return Response.json({
      access_token: 'fixture-access', refresh_token: 'fixture-refresh', expires_in: 3600, token_type: 'bearer', user
    })
    if (url.pathname.startsWith('/rest/v1/rpc/')) return Response.json({ ok: true })
    if (url.pathname.endsWith('/logout')) return new Response(null,{ status: 204 })
    return Response.json(user)
  }
  const make = () => createBcrAuth({ storage, env, transport, log: entry => logs.push(entry) })
  return { calls, logs, vault, make, api: make() }
}

test('configuration privée obligatoire, sans clé privilégiée', () => {
  const storage = { getItem(){}, setItem(){}, removeItem(){} }
  assert.throws(() => createBcrAuth({ env }))
  assert.throws(() => createBcrAuth({ storage, env: { ...env, BCR_PUBLISHABLE_KEY: 'other' } }))
  assert.throws(() => createBcrAuth({ storage, env: { ...env, BCR_AUTH_CALLBACK: 'http://app.example.invalid' } }))
})

test('invité, refus avant envoi et fournisseur non prévu', async () => {
  const { api, calls } = fixture()
  assert.deepEqual(api.guest(), { ok: true, state: 'guest', roles: [] })
  for (const change of [{age:13}, {understood:false}, {province:'?'}, {age:null}, {locale:'es'}]) {
    const data = { ...eligibility, ...change }
    assert.equal((await api.signUp({ ...credentials, eligibility: data })).ok, false)
    assert.equal((await api.oauth('google', data)).ok, false)
    assert.equal((await api.onboard([], data)).ok, false)
  }
  assert.equal((await api.oauth('other', eligibility)).code,'invalid_input')
  assert.equal((await api.signUp({ ...credentials, password: 'court' })).code,'weak_password')
  assert.equal((await api.acceptContract('test','true')).code,'invalid_input')
  assert.equal(calls.length, 0)
})

test('inscription, réponse neutre, aucune preuve, aucun rôle envoyé au fournisseur', async () => {
  const { api, calls } = fixture()
  assert.equal((await api.signUp(credentials)).state,'check_email')
  const { url, body } = calls[0]
  assert.equal(url.pathname,'/auth/v1/signup')
  assert.equal(url.searchParams.get('redirect_to'), env.BCR_AUTH_CALLBACK)
  assert.equal(body.code_challenge_method.toLowerCase(),'s256')
  assert.deepEqual(body.data, {})
  assert.equal(body.age,undefined)
  assert.equal(body.eligibility,undefined)
})

for (const provider of ['apple','google']) test(provider+' avec PKCE par appareil et rappel fixe', async () => {
  const { api, calls, make } = fixture()
  const url = new URL((await api.oauth(provider, eligibility)).url)
  assert.equal(url.pathname,'/auth/v1/authorize')
  assert.equal(url.searchParams.get('provider'),provider)
  assert.equal(url.searchParams.get('redirect_to'),env.BCR_AUTH_CALLBACK)
  assert.equal(url.searchParams.get('code_challenge_method').toLowerCase(),'s256')
  assert.equal((await make().exchange('fixture-code')).state,'signed_in')
  const { body } = calls.at(-1)
  assert.equal(body.auth_code,'fixture-code')
  assert.equal(createHash('sha256').update(body.code_verifier).digest('base64url'),url.searchParams.get('code_challenge'))
})

test('récupération par lien, changement, actualisation et déconnexion', async () => {
  const { api, calls, vault, logs } = fixture()
  assert.equal((await api.recover(credentials.email)).state,'check_email')
  assert.equal(calls[0].url.pathname,'/auth/v1/recover')
  assert.equal(calls[0].url.searchParams.get('redirect_to'), env.BCR_AUTH_CALLBACK)
  assert.equal((await api.exchange('fixture-code')).state,'signed_in')
  assert.equal((await api.updatePassword(credentials.password)).ok,true)
  assert.equal(calls.at(-1).method,'PUT')
  assert.equal(calls.at(-1).url.pathname,'/auth/v1/user')
  assert.equal((await api.refresh()).state,'signed_in')
  assert.equal(calls.at(-1).url.searchParams.get('grant_type'),'refresh_token')
  assert.equal((await api.logout('global')).ok,true)
  assert.equal(calls.at(-1).url.searchParams.get('scope'),'global')
  assert.doesNotMatch(JSON.stringify([...vault.values()]), /fixture-refresh/)
  assert.doesNotMatch(JSON.stringify(logs),/fixture|example.invalid/)
})

test('deux appareils, déconnexion sélective et refus de portée inconnue', async () => {
  const { api, calls } = fixture()
  assert.equal((await api.login(credentials)).state,'signed_in')
  assert.equal(calls[0].url.searchParams.get('grant_type'),'password')
  assert.equal((await api.logout('invalid')).ok,false)
  for (const scope of ['others','local']) {
    assert.equal((await api.logout(scope)).ok,true)
    assert.equal(calls.at(-1).url.searchParams.get('scope'),scope)
  }
})

test('erreurs bilingues et filtrage des journaux', async () => {
  const { api, logs } = fixture(429,'over_request_rate_limit')
  const result = await api.login(credentials)
  assert.equal(result.code,'rate_limited')
  assert.ok(result.message.fr && result.message.en)
  assert.doesNotMatch(JSON.stringify({result, logs}),/fixture|example.invalid|private provider/)
  for (const code of ['email_not_confirmed', 'invalid_credentials', 'captcha_failed']) {
    assert.equal((await fixture(400,code).api.login(credentials)).code,code)
  }
  const duplicate = fixture(422,'user_already_exists')
  assert.equal((await duplicate.api.signUp(credentials)).state,'check_email')
})

test('les sept RPC reçoivent seulement leurs paramètres', async () => {
  const { api, calls } = fixture()
  for (const result of [await api.me(), await api.roles(), await api.onboard(['parent'], eligibility),
    await api.addRole('athlete'), await api.switchRole('athlete'), await api.contract(),
    await api.acceptContract('v1', false)]) assert.equal(result.ok,true)
  assert.deepEqual(calls.map(c=>c.url.pathname.split('/').at(-1)),
    ['me','roles','onboard','add_role','switch_role','contract','accept_contract'].map(n=>'bcr_'+n+'_v1'))
  assert.deepEqual(calls[2].body,{p_roles:['parent'],p_province:'QC',p_age:18,p_locale:'fr',p_understood:true})
  assert.deepEqual(calls.at(-1).body,{p_version:'v1',p_checked:false})
})

test('courriels bilingues et variables Supabase limitées au lien ou au code', async () => {
  for (const name of ['confirmation','recovery','reauthentication','invite','email_change']) {
    const html = await readFile(new URL('./templates/'+name+'.html', import.meta.url),'utf8')
    assert.match(html,/lang="fr"/)
    assert.match(html,/lang="en"/)
    const variable = ['reauthentication','recovery'].includes(name) ? '{{ .Token }}'
      : name === 'confirmation' ? '{{ .TokenHash }}' : '{{ .ConfirmationURL }}'
    const found = html.match(/{{[^}]+}}/g)
    assert.deepEqual(found.filter(v=>v===variable),[variable,variable])
    assert.deepEqual(found.filter(v=>v!==variable),
      name === 'email_change' ? ['{{ .NewEmail }}','{{ .NewEmail }}']
        : name === 'confirmation' ? ['{{ .SiteURL }}','{{ .SiteURL }}'] : [])
    // Un lien direct serait usé par l'antivirus de la messagerie : la page du site demande un toucher.
    if (name === 'confirmation') assert.equal(html.split('href="{{ .SiteURL }}/confirmer?jeton={{ .TokenHash }}"').length,3)
    assert.doesNotMatch(html,/<script\b|https?:|\.Data/i)
  }
})
