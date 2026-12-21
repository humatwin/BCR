// node --experimental-strip-types --test supabase/functions/bcr-handoff/handler.test.ts
// Supabase est simulé : aucun appel réseau, aucune clé réelle.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createHandler, type Env } from './handler.ts'

const base = 'https://tfhofsevbgrdeypryuqk.supabase.co'
const env: Env = { base, allowedBase: base, secret: 'sb_secret_x', origins: ['https://bcrapp.ca'] }
const code = 'a'.repeat(64)
const user = '00000000-0000-4000-c000-000000000001'

function fixture(redeem: any = { ok: true, user_id: user, email: 'p@example.invalid' },
                 link: any = { id: user, hashed_token: 'f'.repeat(56) }) {
  const calls: { url: string, body: any, headers: any }[] = []
  const fetch = (async (url: string, init: any) => {
    calls.push({ url, body: JSON.parse(init.body), headers: init.headers })
    if (url.endsWith('/rest/v1/rpc/bcr_web_handoff_redeem_v1')) return Response.json(redeem)
    if (url.endsWith('/auth/v1/admin/generate_link')) return Response.json(link)
    throw Error('Appel imprévu ' + url)
  }) as typeof globalThis.fetch
  return { calls, handle: createHandler(env, { fetch }) }
}
const post = (body: unknown, origin = 'https://bcrapp.ca') => new Request(base + '/functions/v1/bcr-handoff', {
  method: 'POST', headers: { origin, 'content-type': 'application/json' }, body: JSON.stringify(body) })

test('Un code valide donne une empreinte de connexion pour le même compte, sans courriel', async () => {
  const { calls, handle } = fixture()
  const r = await handle(post({ code }))
  assert.equal(r.status, 200)
  assert.deepEqual(await r.json(), { ok: true, token_hash: 'f'.repeat(56), type: 'magiclink' })
  assert.equal(r.headers.get('access-control-allow-origin'), 'https://bcrapp.ca')
  assert.equal(r.headers.get('cache-control'), 'no-store')
  assert.deepEqual(calls[0].body, { p_code: code })
  assert.deepEqual(calls[1].body, { type: 'magiclink', email: 'p@example.invalid' })
  assert.equal(calls[1].headers.apikey, 'sb_secret_x')
})

test('Autre origine, format invalide ou mauvaise méthode : aucun appel à Supabase', async () => {
  const { calls, handle } = fixture()
  assert.equal((await handle(post({ code }, 'https://evil.example'))).status, 403)
  assert.equal((await handle(post({ code }, ''))).status, 403)
  for (const bad of ['A'.repeat(64), 'a'.repeat(63), 'a'.repeat(65), 12, null, '../' + 'a'.repeat(61)])
    assert.equal((await handle(post({ code: bad }))).status, 400)
  const get = new Request(base, { method: 'GET', headers: { origin: 'https://bcrapp.ca' } })
  assert.equal((await handle(get)).status, 405)
  const pre = new Request(base, { method: 'OPTIONS', headers: { origin: 'https://bcrapp.ca' } })
  assert.equal((await handle(pre)).status, 204)
  assert.equal(calls.length, 0)
})

test('Code déjà utilisé ou expiré : refus, aucun lien généré', async () => {
  const { calls, handle } = fixture({ ok: false, code: 'handoff_invalid' })
  const r = await handle(post({ code }))
  assert.equal(r.status, 400)
  assert.equal((await r.json()).code, 'handoff_invalid')
  assert.equal(calls.length, 1)
})

test('Lien généré pour un autre compte ou sans empreinte : refusé', async () => {
  for (const link of [{ id: '00000000-0000-4000-c000-000000000002', hashed_token: 'f'.repeat(56) },
                      { id: user }, { id: user, hashed_token: '<script>' }]) {
    const { handle } = fixture(undefined, link)
    const r = await handle(post({ code }))
    assert.equal(r.status, 503)
    assert.equal((await r.json()).token_hash, undefined)
  }
})

test('Seul le projet staging est accepté', async () => {
  const handle = createHandler({ ...env, base: 'https://autre.supabase.co' }, { fetch: (() => { throw Error() }) as any })
  assert.equal((await handle(post({ code }))).status, 503)
})
