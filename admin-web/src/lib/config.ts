// Configuration publique du site. La clé publiable n'est pas un secret ; les droits viennent des RPC.
export const PRODUCTION_REF = 'lzqcugneykyvfzttbjdm';

export interface Config {
  url: string;
  key: string;
}

export function readConfig(env: Record<string, string | undefined>): Config {
  const url = (env.VITE_SUPABASE_URL ?? '').replace(/\/+$/, '');
  const key = env.VITE_SUPABASE_PUBLISHABLE_KEY ?? '';
  if (!/^https:\/\/[a-z0-9]{20}\.supabase\.co$/.test(url)) throw new Error('VITE_SUPABASE_URL invalide');
  // Garde-fou : le site d'administration ne parle jamais à la production tant qu'elle n'est pas autorisée.
  if (url.includes(PRODUCTION_REF)) throw new Error('Production interdite');
  if (!key || key.startsWith('sb_secret_')) throw new Error('Clé publiable manquante ou clé secrète refusée');
  return { url, key };
}
