// Fonction Edge réveillée toutes les 5 minutes par bcr_app.monitor_wake() (migration 62).
// Voir handler.ts et docs/alertes-pannes.md. Déployer avec verify_jwt désactivé.
// Secrets facultatifs : BCR_RESEND_KEY (envoi des alertes) et BCR_LOGS_TOKEN (lecture des journaux du projet).
import { createHandler } from './handler.ts'

const staging = 'https://tfhofsevbgrdeypryuqk.supabase.co', prod = 'https://lzqcugneykyvfzttbjdm.supabase.co'
const secrets = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') || '{}').default
const publishable = JSON.parse(Deno.env.get('SUPABASE_PUBLISHABLE_KEYS') || '{}').default
Deno.serve(createHandler({
  base: Deno.env.get('SUPABASE_URL') ?? '',
  secret: secrets || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '',
  publishable: publishable || Deno.env.get('SUPABASE_ANON_KEY') || '',
  resendKey: (Deno.env.get('BCR_RESEND_KEY') ?? '').trim(),
  logsToken: (Deno.env.get('BCR_LOGS_TOKEN') ?? '').trim(),
  staging, prod
}, (input, init) => fetch(input, init)))
