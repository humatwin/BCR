export interface Incident {
  id: number; scope: 'base' | 'probe' | 'app' | 'test'; severity: 'critical' | 'warning'; title: string; impact: string; action: string;
  details: [string, string][]; occurrences: number; opened_at: string; last_seen_at: string; closed_at: string | null; mailed_at: string | null;
}
export interface Monitor {
  enabled: boolean; checked_at: string | null; late: boolean; logs_state: string | null; mail_state: string | null; mail_to: string | null;
}
export interface Incidents { items: Incident[]; open: number; monitor: Monitor }

// Une seule erreur de l'app, sans gravité : enregistrée sans courriel (migration 65).
export const isolated = (i: Incident) => i.scope === 'app' && i.severity === 'warning' && i.occurrences === 1;

// Ce qui empêche la surveillance de faire son travail, en clair. Liste vide : tout est branché.
export function monitorProblems(m: Monitor): string[] {
  if (!m.enabled) return ['La surveillance est arrêtée.'];
  const list: string[] = [];
  if (m.late) list.push('La surveillance ne répond plus depuis plus de 15 minutes. Une panne récente peut manquer ici.');
  if (m.logs_state && m.logs_state !== 'ready')
    list.push(m.logs_state === 'missing'
      ? 'Les erreurs vécues dans l\'app ne sont pas lues : le secret BCR_LOGS_TOKEN manque dans Supabase.'
      : `Les erreurs vécues dans l'app ne sont pas lues pour l'instant (${m.logs_state}).`);
  if (!m.mail_to) list.push('Aucune adresse courriel n\'est réglée pour les alertes.');
  if (m.mail_state && m.mail_state !== 'ready')
    list.push(m.mail_state === 'missing'
      ? 'Aucun courriel ne part : le secret BCR_RESEND_KEY manque dans Supabase.'
      : `Le dernier courriel d'alerte n'est pas parti (${m.mail_state}). Un nouvel essai est prévu.`);
  return list;
}

export function duration(from: string, to: string | number): string {
  const min = Math.max(1, Math.round((new Date(to).getTime() - new Date(from).getTime()) / 60000));
  if (min < 60) return `${min} min`;
  const h = Math.floor(min / 60);
  return h < 48 ? `${h} h ${String(min % 60).padStart(2, '0')}` : `${Math.round(h / 24)} jours`;
}
