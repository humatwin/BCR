import { describe, expect, it } from 'vitest';
import { isoToLocalInput, localInputToIso } from './format';

describe('heure de Montréal', () => {
  it('hiver (UTC-5)', () => expect(localInputToIso('2026-12-20T09:30')).toBe('2026-12-20T14:30:00.000Z'));
  it('été (UTC-4)', () => expect(localInputToIso('2026-07-01T09:30')).toBe('2026-07-01T13:30:00.000Z'));
  it('aller-retour', () => expect(isoToLocalInput('2026-12-20T14:30:00.000Z')).toBe('2026-12-20T09:30'));
  it('vide', () => expect(localInputToIso('')).toBeNull());
});
