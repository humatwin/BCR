import type { SupabaseClient } from '@supabase/supabase-js';

export interface RpcError {
  ok: false;
  code: string;
  field?: string;
  message?: { fr?: string; en?: string };
}
export type RpcResult<T> = ({ ok: true } & T) | RpcError;

export class BcrError extends Error {
  code: string;
  field?: string;
  constructor(code: string, message: string, field?: string) {
    super(message);
    this.code = code;
    this.field = field;
  }
}

const FALLBACK: Record<string, string> = {
  role_denied: "Accès refusé : session administrateur avec code 2FA requise.",
  session_required: 'Session expirée. Reconnecte-toi.',
  invalid_input: 'Données invalides.',
  invalid_field: 'Un champ est invalide.',
  conflict: "Quelqu'un a modifié cet élément entre-temps. Recharge la page.",
  highlight_changed: "Ce moment a changé entre-temps. Recharge la page.",
  not_found: 'Élément introuvable.',
  rate_limited: 'Trop de demandes. Réessaie dans une minute.',
  network: 'Réseau indisponible. Réessaie.',
  media_unavailable: 'Service vidéo indisponible.',
  clip_length: "L'extrait doit durer de 5 à 60 secondes.",
  invalid_video: 'Fichier vidéo MP4 illisible.',
};

export function messageFor(code: string, fr?: string): string {
  return fr || FALLBACK[code] || `Erreur (${code}).`;
}

// Convertit une réponse { ok:false } en exception lisible ; les erreurs réseau ou SQL deviennent `network`.
export function unwrap<T>(data: unknown, error: { message?: string } | null): { ok: true } & T {
  if (error || data == null || typeof data !== 'object') throw new BcrError('network', messageFor('network'));
  const r = data as RpcResult<T>;
  if (r.ok !== true) {
    const e = r as RpcError;
    throw new BcrError(e.code ?? 'unknown', messageFor(e.code ?? 'unknown', e.message?.fr), e.field);
  }
  return r;
}

export async function callRpc<T = Record<string, unknown>>(
  client: SupabaseClient,
  name: string,
  params: Record<string, unknown> = {},
): Promise<{ ok: true } & T> {
  if (!/^bcr_[a-z0-9_]+_v[0-9]+$/.test(name)) throw new BcrError('invalid_input', 'Fonction inconnue');
  const { data, error } = await client.rpc(name, params);
  return unwrap<T>(data, error);
}
