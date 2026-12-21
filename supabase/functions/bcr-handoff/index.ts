// Passage de l'app au site BCR Photos sans reconnexion, préproduction seulement (migration 50).
// Déployée avec verify_jwt désactivé : le visiteur du site n'a pas encore de session ; le code à usage
// unique est la seule preuve acceptée, et seule l'origine du site peut l'échanger.
import { createHandler } from './handler.ts'

const keys = (name: string) => JSON.parse(Deno.env.get(name) || '{}').default
Deno.serve(createHandler({
  base: Deno.env.get('SUPABASE_URL') ?? '',
  allowedBase: 'https://tfhofsevbgrdeypryuqk.supabase.co',
  secret: keys('SUPABASE_SECRET_KEYS') || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '',
  origins: ['https://bcrapp.ca', 'https://bcr-photos.jyys2r4zwt.chatgpt.site']
}, { fetch: (input, init) => fetch(input, init) }))
