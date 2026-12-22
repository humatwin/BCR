// Fonction Edge des achats Analyste. Voir handler.ts, apple.ts et docs/abonnements-analyste.md.
// Déployer avec verify_jwt désactivé : Apple n'envoie pas de jeton, et la base vérifie la session de l'app.
import { createHandler } from './handler.ts'
import { appleVerifier } from './apple.ts'

const staging = 'https://tfhofsevbgrdeypryuqk.supabase.co', production = 'https://lzqcugneykyvfzttbjdm.supabase.co'
const base = Deno.env.get('SUPABASE_URL') ?? ''
const keys = (name: string) => JSON.parse(Deno.env.get(name) || '{}').default
const verifier = appleVerifier({
  bundleId: 'com.badmintoncanada.bcr',
  appId: 6758222166,
  // La revue d'Apple et TestFlight achètent en Sandbox avec l'app de production : les deux y sont acceptés.
  environments: base === production ? ['Production', 'Sandbox'] : ['Sandbox']
})
Deno.serve(createHandler({
  base,
  publicKey: keys('SUPABASE_PUBLISHABLE_KEYS') || Deno.env.get('SUPABASE_ANON_KEY') || '',
  secret: keys('SUPABASE_SECRET_KEYS') || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '',
  allowedBases: [staging, production]
}, verifier, (input, init) => fetch(input, init)))
