// Service de paiement BCR Photos, préproduction seulement (voir handler.ts et docs/bcr-photos-stripe.md).
// Secrets attendus (tableau de bord Supabase › Edge Functions › Secrets) : STRIPE_SECRET_KEY (sk_test_),
// STRIPE_WEBHOOK_SECRETS (whsec_, séparés par des virgules) et, au besoin, BCR_PUBLIC_URL.
import { createHandler } from './handler.ts'

const keys = (name: string) => JSON.parse(Deno.env.get(name) || '{}').default
const handle = createHandler({
  base: Deno.env.get('SUPABASE_URL') ?? '',
  publicKey: keys('SUPABASE_PUBLISHABLE_KEYS') || Deno.env.get('SUPABASE_ANON_KEY') || '',
  secret: keys('SUPABASE_SECRET_KEYS') || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '',
  stripeKey: Deno.env.get('STRIPE_SECRET_KEY') ?? '',
  webhookSecrets: (Deno.env.get('STRIPE_WEBHOOK_SECRETS') ?? '').split(',').map(s => s.trim()).filter(Boolean),
  publicUrl: Deno.env.get('BCR_PUBLIC_URL') || 'https://bcrapp.ca',
  allowedBase: 'https://tfhofsevbgrdeypryuqk.supabase.co'
}, { fetch: (input, init) => fetch(input, init), now: () => Date.now() })

Deno.serve(handle)
