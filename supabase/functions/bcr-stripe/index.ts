// Service de paiement BCR Photos, staging et production (voir handler.ts et docs/bcr-photos-stripe.md).
// Secrets attendus (tableau de bord Supabase › Edge Functions › Secrets) : STRIPE_SECRET_KEY (sk_test_, ou sk_live_ en production),
// STRIPE_WEBHOOK_SECRET (destination Connect), STRIPE_WEBHOOK_SECRET_V2 (événements v2) et, au besoin, BCR_PUBLIC_URL et BCR_SITE_ORIGINS.
import { createHandler } from './handler.ts'

const keys = (name: string) => JSON.parse(Deno.env.get(name) || '{}').default
const handle = createHandler({
  base: Deno.env.get('SUPABASE_URL') ?? '',
  publicKey: keys('SUPABASE_PUBLISHABLE_KEYS') || Deno.env.get('SUPABASE_ANON_KEY') || '',
  secret: keys('SUPABASE_SECRET_KEYS') || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '',
  stripeKey: (Deno.env.get('STRIPE_SECRET_KEY') ?? '').trim(),
  // Un secret par destination de webhook (Connect et événements v2), ou une liste dans STRIPE_WEBHOOK_SECRETS.
  webhookSecrets: ['STRIPE_WEBHOOK_SECRETS', 'STRIPE_WEBHOOK_SECRET', 'STRIPE_WEBHOOK_SECRET_V2']
    .flatMap(name => (Deno.env.get(name) ?? '').split(',')).map(s => s.trim()).filter(Boolean),
  publicUrl: Deno.env.get('BCR_PUBLIC_URL') || 'https://bcrapp.ca',
  // Staging (clé de test seulement) et production (clé de test ou live).
  allowedBases: ['https://tfhofsevbgrdeypryuqk.supabase.co', 'https://lzqcugneykyvfzttbjdm.supabase.co'],
  liveBase: 'https://lzqcugneykyvfzttbjdm.supabase.co',
  // Sites autorisés en CORS, séparés par des virgules. Par défaut : l'origine de BCR_PUBLIC_URL (https://bcrapp.ca).
  origins: Deno.env.get('BCR_SITE_ORIGINS') ? Deno.env.get('BCR_SITE_ORIGINS')!.split(',').map(s => s.trim()) : undefined
}, { fetch: (input, init) => fetch(input, init), now: () => Date.now() })

Deno.serve(handle)
