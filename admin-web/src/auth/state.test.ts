import { describe, expect, it } from 'vitest';
import { decideGate } from './state';

const base = { hasSession: true, sessionValid: true, admin: true, onboarding: false, active: false, currentLevel: 'aal1', nextLevel: 'aal1' };

describe('decideGate', () => {
  it('sans session : connexion', () => expect(decideGate({ ...base, hasSession: false })).toBe('signed_out'));
  it('session refusée par le serveur (suspendu, expirée)', () =>
    expect(decideGate({ ...base, sessionValid: false })).toBe('suspended'));
  it('compte non administrateur : refusé, même en aal2', () =>
    expect(decideGate({ ...base, admin: false, currentLevel: 'aal2', nextLevel: 'aal2' })).toBe('not_admin'));
  it('compte sans inscription BCR : inscription, jamais d\'accès', () =>
    expect(decideGate({ ...base, admin: false, onboarding: true, active: true, currentLevel: 'aal2', nextLevel: 'aal2' })).toBe('onboarding'));
  it('administrateur sans facteur : inscription 2FA', () => expect(decideGate(base)).toBe('enroll'));
  it('administrateur avec facteur, session aal1 : code demandé', () =>
    expect(decideGate({ ...base, nextLevel: 'aal2' })).toBe('challenge'));
  it('aal2 et serveur actif : prêt', () =>
    expect(decideGate({ ...base, currentLevel: 'aal2', nextLevel: 'aal2', active: true })).toBe('ready'));
  it('aal2 côté client mais serveur inactif : jamais prêt', () =>
    expect(decideGate({ ...base, currentLevel: 'aal2', nextLevel: 'aal2', active: false })).toBe('challenge'));
});
