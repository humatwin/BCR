import { describe, expect, it } from 'vitest';
import { duration, isolated, monitorProblems, type Incident, type Monitor } from './incidents';

const ok: Monitor = { enabled: true, checked_at: '2026-12-26T15:00:00Z', late: false, logs_state: 'ready', mail_state: 'ready', mail_to: 'a@example.invalid' };
describe('surveillance', () => {
  it('ne signale rien quand tout est branché', () => expect(monitorProblems(ok)).toEqual([]));
  it('nomme chaque secret manquant', () => {
    const text = monitorProblems({ ...ok, logs_state: 'missing', mail_state: 'missing' }).join(' ');
    expect(text).toContain('BCR_LOGS_TOKEN');
    expect(text).toContain('BCR_RESEND_KEY');
  });
  it('signale un retard, un envoi refusé et une adresse absente', () => {
    expect(monitorProblems({ ...ok, late: true, mail_state: 'resend_429', mail_to: null })).toHaveLength(3);
  });
  it('arrêtée : un seul message', () => expect(monitorProblems({ ...ok, enabled: false, late: true })).toEqual(['La surveillance est arrêtée.']));
  it('durées', () => {
    expect(duration('2026-12-26T15:00:00Z', '2026-12-26T15:00:10Z')).toBe('1 min');
    expect(duration('2026-12-26T15:00:00Z', '2026-12-26T16:35:00Z')).toBe('1 h 35');
    expect(duration('2026-12-20T00:00:00Z', '2026-12-26T00:00:00Z')).toBe('6 jours');
  });
  it('erreur isolée : une seule, dans l\'app, sans gravité', () => {
    const one = { scope: 'app', severity: 'warning', occurrences: 1 } as Incident;
    expect(isolated(one)).toBe(true);
    expect([{ occurrences: 2 }, { severity: 'critical' }, { scope: 'probe' }].map((x) => isolated({ ...one, ...x } as Incident))).toEqual([false, false, false]);
  });
});
