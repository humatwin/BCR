import { createClient } from '@supabase/supabase-js';
import { readConfig } from './config';

export const config = readConfig(import.meta.env as Record<string, string | undefined>);

// Session gardée dans sessionStorage : elle disparaît à la fermeture de l'onglet.
export const supabase = createClient(config.url, config.key, {
  auth: { persistSession: true, storage: window.sessionStorage, autoRefreshToken: true, detectSessionInUrl: false },
});
