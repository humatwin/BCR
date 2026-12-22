// Vérification des achats par la bibliothèque officielle d'Apple : chaîne de certificats, révocation en ligne,
// identifiant de l'app et environnement.
import { Environment, SignedDataVerifier, VerificationException, VerificationStatus } from 'npm:@apple/app-store-server-library@3.1.0'
import { Buffer } from 'node:buffer'
import { Refusal, type Transaction, type Verifier } from './handler.ts'

// Apple Root CA - G3, https://www.apple.com/certificateauthority/
// SHA-256 63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179, contrôlé dans apple.test.ts.
export const appleRootG3 = 'MIICQzCCAcmgAwIBAgIILcX8iNLFS5UwCgYIKoZIzj0EAwMwZzEbMBkGA1UEAwwSQXBwbGUgUm9vdCBDQSAtIEczMSYwJAYDVQQLDB1BcHBsZSBDZXJ0aWZpY2F0aW9uIEF1dGhvcml0eTETMBEGA1UECgwKQXBwbGUgSW5jLjELMAkGA1UEBhMCVVMwHhcNMTQwNDMwMTgxOTA2WhcNMzkwNDMwMTgxOTA2WjBnMRswGQYDVQQDDBJBcHBsZSBSb290IENBIC0gRzMxJjAkBgNVBAsMHUFwcGxlIENlcnRpZmljYXRpb24gQXV0aG9yaXR5MRMwEQYDVQQKDApBcHBsZSBJbmMuMQswCQYDVQQGEwJVUzB2MBAGByqGSM49AgEGBSuBBAAiA2IABJjpLz1AcqTtkyJygRMc3RCV8cWjTnHcFBbZDuWmBSp3ZHtfTjjTuxxEtX/1H7YyYl3J6YRbTzBPEVoA/VhYDKX1DyxNB0cTddqXl5dvMVztK517IDvYuVTZXpmkOlEKMaNCMEAwHQYDVR0OBBYEFLuw3qFYM4iapIqZ3r6966/ayySrMA8GA1UdEwEB/wQFMAMBAf8wDgYDVR0PAQH/BAQDAgEGMAoGCCqGSM49BAMDA2gAMGUCMQCD6cHEFl4aXTQY2e3v9GwOAEZLuN+yRhHFD/3meoyhpmvOwgPUnPWTxnS4at+qIxUCMG1mihDK1A3UT82NQz60imOlM27jbdoXt2QfyFMm+YhidDkLF1vLUagM6BgD56KyKA=='

type Options = { bundleId: string; appId: number; environments: string[]; roots?: string[]; online?: boolean }

export function appleVerifier({ bundleId, appId, environments, roots = [appleRootG3], online = true }: Options): Verifier {
  const certificates = roots.map(root => Buffer.from(root, 'base64'))
  const verifiers = new Map(environments.map(name => [name,
    new SignedDataVerifier(certificates, online, name as Environment, bundleId, appId)]))
  // L'environnement annoncé choisit seulement le vérificateur, qui le recontrôle après la signature.
  async function verify<T>(jws: string, environment: (payload: any) => string, run: (v: SignedDataVerifier) => Promise<unknown>): Promise<T> {
    let name = ''
    try { name = environment(JSON.parse(Buffer.from(jws.split('.')[1], 'base64url').toString())) } catch { /* refusé plus bas */ }
    const verifier = verifiers.get(name)
    if (!verifier) throw new Refusal(422)
    try { return await run(verifier) as T }
    catch (e) {
      const retry = e instanceof VerificationException && e.status === VerificationStatus.RETRYABLE_VERIFICATION_FAILURE
      throw new Refusal(retry ? 503 : 422)
    }
  }
  return {
    transaction: jws => verify<Transaction>(jws, p => p.environment, v => v.verifyAndDecodeTransaction(jws)),
    notification: jws => verify(jws, p => (p.data ?? p.summary)?.environment, v => v.verifyAndDecodeNotification(jws))
  }
}
