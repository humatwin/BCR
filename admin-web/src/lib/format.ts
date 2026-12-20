const TZ = 'America/Toronto'; // heure de Montréal

export function dateTime(v?: string | null): string {
  if (!v) return '—';
  const d = new Date(v);
  if (Number.isNaN(d.getTime())) return '—';
  return new Intl.DateTimeFormat('fr-CA', { timeZone: TZ, dateStyle: 'medium', timeStyle: 'short' }).format(d);
}

export function day(v?: string | null): string {
  if (!v) return '—';
  const d = new Date(v.length === 10 ? `${v}T12:00:00Z` : v);
  if (Number.isNaN(d.getTime())) return '—';
  return new Intl.DateTimeFormat('fr-CA', { timeZone: TZ, dateStyle: 'medium' }).format(d);
}

// Valeur d'un champ datetime-local (heure de Montréal) vers ISO UTC, et l'inverse.
export function localInputToIso(v: string): string | null {
  if (!v) return null;
  const [date, time] = v.split('T');
  const [y, m, d] = date.split('-').map(Number);
  const [hh, mm] = time.split(':').map(Number);
  // Décalage de Montréal à cette date : essai à partir de l'heure UTC équivalente.
  const guess = Date.UTC(y, m - 1, d, hh, mm);
  const offset = tzOffsetMinutes(new Date(guess));
  return new Date(guess - offset * 60000).toISOString();
}

export function isoToLocalInput(v?: string | null): string {
  if (!v) return '';
  const d = new Date(v);
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
  }).formatToParts(d);
  const g = (t: string) => parts.find((p) => p.type === t)?.value ?? '00';
  return `${g('year')}-${g('month')}-${g('day')}T${g('hour')}:${g('minute')}`;
}

function tzOffsetMinutes(d: Date): number {
  const local = isoToLocalInput(d.toISOString());
  const [date, time] = local.split('T');
  const [y, m, dd] = date.split('-').map(Number);
  const [hh, mm] = time.split(':').map(Number);
  return Math.round((Date.UTC(y, m - 1, dd, hh, mm) - Math.floor(d.getTime() / 60000) * 60000) / 60000);
}

export function pct(v?: number | null): string {
  return v == null ? '—' : `${Number(v).toLocaleString('fr-CA', { maximumFractionDigits: 1 })} %`;
}

export function shortId(v?: string | null): string {
  return v ? v.replace(/^BCR-/, '').slice(0, 8) : '—';
}
