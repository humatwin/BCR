// Fonction Edge réveillée par bcr_app.cleanup_wake() (migration 52). Voir handler.ts et docs/suppression-compte.md.
// Déployer avec verify_jwt désactivé. STRIPE_SECRET_KEY est le même secret que pour bcr-stripe et bcr-web.
import { createHandler } from './handler.ts'

const prod = 'https://lzqcugneykyvfzttbjdm.supabase.co'
const keys = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') || '{}').default
Deno.serve(createHandler({
  base: Deno.env.get('SUPABASE_URL') ?? '',
  secret: keys || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '',
  stripeKey: (Deno.env.get('STRIPE_SECRET_KEY') ?? '').trim(),
  allowedBases: ['https://tfhofsevbgrdeypryuqk.supabase.co', prod],
  liveBase: prod
}, (input, init) => fetch(input, init)))
