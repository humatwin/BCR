// Fonction du site BCR Photos (galerie, médias, abonnement et achats), production. Le webhook reste dans bcr-stripe.
// Secrets : STRIPE_SECRET_KEY, STRIPE_WEBHOOK_SECRET(S), et BCR_MEDIA_SERVICE (adresse Cloud Run de production, finissant par /).
import { serveWeb } from './web.ts'
const keys = (name: string) => JSON.parse(Deno.env.get(name) || '{}').default
Deno.serve(serveWeb({
  base: Deno.env.get('SUPABASE_URL') ?? '',
  publicKey: keys('SUPABASE_PUBLISHABLE_KEYS') || Deno.env.get('SUPABASE_ANON_KEY') || '',
  secret: keys('SUPABASE_SECRET_KEYS') || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '',
  stripeKey: (Deno.env.get('STRIPE_SECRET_KEY') ?? '').trim(),
  webhookSecrets: ['STRIPE_WEBHOOK_SECRETS','STRIPE_WEBHOOK_SECRET','STRIPE_WEBHOOK_SECRET_V2']
    .flatMap(k=>(Deno.env.get(k)||'').split(',')).map(k=>k.trim()).filter(Boolean),
  allowedBases: ['https://lzqcugneykyvfzttbjdm.supabase.co'],
  liveBase: 'https://lzqcugneykyvfzttbjdm.supabase.co',
  publicUrl: 'https://bcrapp.ca',
  origins: ['https://www.bcrapp.ca', 'https://bcr-photos.jyys2r4zwt.chatgpt.site']
},fetch,(Deno.env.get('BCR_MEDIA_SERVICE') ?? '').trim()))
