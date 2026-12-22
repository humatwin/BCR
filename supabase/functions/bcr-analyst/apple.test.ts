// deno test --allow-all --no-check supabase/functions/bcr-analyst/apple.test.ts
// Chaîne de certificats fabriquée ici avec openssl, avec les marqueurs d'Apple. Aucun appel réseau.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash, createPrivateKey, sign } from 'node:crypto'
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { appleRootG3, appleVerifier } from './apple.ts'

const dir = mkdtempSync(tmpdir() + '/bcr-pki-')
const ssl = (...args: string[]) => execFileSync('openssl', args, { cwd: dir, stdio: 'pipe' })
function issue(name: string, extensions: string, issuer?: string) {
  writeFileSync(dir + '/' + name + '.ext', extensions)
  ssl('ecparam', '-name', issuer && name.startsWith('leaf') ? 'prime256v1' : 'secp384r1', '-genkey', '-noout', '-out', name + '.key')
  ssl('req', '-new', '-key', name + '.key', '-subj', '/CN=BCR test ' + name, '-out', name + '.csr')
  ssl('x509', '-req', '-in', name + '.csr', '-days', '30', '-sha384', '-extfile', name + '.ext', '-out', name + '.pem',
    ...(issuer ? ['-CA', issuer + '.pem', '-CAkey', issuer + '.key', '-CAcreateserial'] : ['-signkey', name + '.key']))
  ssl('x509', '-in', name + '.pem', '-outform', 'der', '-out', name + '.der')
}
const ca = 'basicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign,cRLSign\n'
issue('root', ca); issue('inter', ca + '1.2.840.113635.100.6.2.1=ASN1:NULL\n', 'root')
issue('leaf', 'basicConstraints=critical,CA:FALSE\n1.2.840.113635.100.6.11.1=ASN1:NULL\n', 'inter')
issue('leafplain', 'basicConstraints=critical,CA:FALSE\n', 'inter')
issue('rogue', ca)
const der = (name: string) => readFileSync(dir + '/' + name + '.der').toString('base64')
const encode = (v: unknown) => Buffer.from(JSON.stringify(v)).toString('base64url')
function jws(payload: object, leaf = 'leaf', key = leaf) {
  const body = encode({ alg: 'ES256', x5c: [der(leaf), der('inter'), der('root')] }) + '.' + encode(payload)
  return body + '.' + sign('sha256', Buffer.from(body), { key: createPrivateKey(readFileSync(dir + '/' + key + '.key')), dsaEncoding: 'ieee-p1363' }).toString('base64url')
}
const options = { bundleId: 'com.badmintoncanada.bcr', appId: 6758222166, environments: ['Production', 'Sandbox'], roots: [der('root')], online: false }
const tx = { bundleId: options.bundleId, environment: 'Sandbox', transactionId: '1', signedDate: Date.now() }
const verifier = appleVerifier(options)
const status = (code: number) => (e: any) => e.status === code

test('racine Apple G3 authentique', () => {
  assert.equal(createHash('sha256').update(Buffer.from(appleRootG3, 'base64')).digest('hex'),
    '63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179')
})
test('transaction et notification signées acceptées', async () => {
  assert.equal((await verifier.transaction(jws(tx))).transactionId, '1')
  assert.equal((await verifier.transaction(jws({ ...tx, environment: 'Production' }))).environment, 'Production')
  const data = { bundleId: options.bundleId, environment: 'Production', appAppleId: options.appId, signedTransactionInfo: 'x' }
  assert.equal((await verifier.notification(jws({ notificationType: 'REFUND', signedDate: Date.now(), data }))).data?.signedTransactionInfo, 'x')
  await assert.rejects(verifier.notification(jws({ data: { ...data, appAppleId: 1 }, signedDate: Date.now() })), status(422))
})
test('contenu modifié, clé étrangère, autre app, autre environnement refusés', async () => {
  const [h, , s] = jws(tx).split('.')
  const refused = [h + '.' + encode({ ...tx, transactionId: '2' }) + '.' + s, jws(tx, 'leaf', 'leafplain'), jws(tx, 'leafplain'),
    jws({ ...tx, bundleId: 'autre' }), jws({ ...tx, environment: 'Xcode' }), encode({ alg: 'none' }) + '.' + encode(tx) + '.', 'x', '']
  for (const [i, value] of refused.entries()) await assert.rejects(verifier.transaction(value), status(422), 'cas ' + i)
})
test('racine inconnue refusée, y compris la vraie racine d’Apple pour une chaîne fabriquée', async () => {
  await assert.rejects(appleVerifier({ ...options, roots: [der('rogue')] }).transaction(jws(tx)), status(422))
  await assert.rejects(appleVerifier({ ...options, roots: undefined }).transaction(jws(tx)), status(422))
})
test('staging refuse un achat de production', async () => {
  await assert.rejects(appleVerifier({ ...options, environments: ['Sandbox'] }).transaction(jws({ ...tx, environment: 'Production' })), status(422))
})
