// Configuration publique du site. La clé publiable n'est pas un secret ; les droits viennent des RPC.
// Projets Supabase de BCR. Le site en ligne utilise la production ; le staging reste possible en local.
const ENVIRONMENTS: Record<string, string> = {
  lzqcugneykyvfzttbjdm: 'Production',
  tfhofsevbgrdeypryuqk: 'Staging',
};

export interface Config {
  url: string;
  key: string;
  environment: string;
}

export function readConfig(env: Record<string, string | undefined>): Config {
  const url = (env.VITE_SUPABASE_URL ?? '').replace(/\/+$/, '');
  const key = env.VITE_SUPABASE_PUBLISHABLE_KEY ?? '';
  const ref = /^https:\/\/([a-z0-9]{20})\.supabase\.co$/.exec(url)?.[1] ?? '';
  const environment = ENVIRONMENTS[ref];
  if (!environment) throw new Error('VITE_SUPABASE_URL invalide');
  if (!key || key.startsWith('sb_secret_')) throw new Error('Clé publiable manquante ou clé secrète refusée');
  return { url, key, environment };
}
