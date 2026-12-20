import { supabase } from './supabase';
import { callRpc } from './rpc';

// Raccourci : toutes les fonctions passent par le client connecté (JWT aal2).
export const rpc = <T = Record<string, unknown>>(name: string, params: Record<string, unknown> = {}) =>
  callRpc<T>(supabase, name, params);

export interface EventItem { id: string; title: string; starts_on: string | null; ends_on: string | null }
export interface MatchPlayer { id_bcr: string; name: string; side: 'A' | 'B'; won?: boolean }
export interface MatchItem { day: string; match: string; discipline: string; players: MatchPlayer[] }
