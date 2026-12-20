import { describe, expect, it, vi } from 'vitest';
import { BcrError, callRpc, unwrap } from './rpc';

describe('unwrap', () => {
  it('renvoie une réponse ok', () => expect(unwrap({ ok: true, items: [1] }, null)).toEqual({ ok: true, items: [1] }));
  it('lève le message français du serveur', () => {
    try {
      unwrap({ ok: false, code: 'invalid_field', field: 'title_fr', message: { fr: 'Titre trop long' } }, null);
      throw new Error('attendu');
    } catch (e) {
      expect(e).toBeInstanceOf(BcrError);
      expect((e as BcrError).message).toBe('Titre trop long');
      expect((e as BcrError).field).toBe('title_fr');
    }
  });
  it('message de repli pour role_denied', () =>
    expect(() => unwrap({ ok: false, code: 'role_denied' }, null)).toThrow(/2FA/));
  it('erreur réseau', () => expect(() => unwrap(null, { message: 'x' })).toThrow(/Réseau/));
});

describe('callRpc', () => {
  it('refuse un nom de fonction hors BCR', async () => {
    const client = { rpc: vi.fn() } as never;
    await expect(callRpc(client, 'pg_sleep')).rejects.toThrow();
  });
  it('transmet les paramètres', async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { ok: true, items: [] }, error: null });
    await callRpc({ rpc } as never, 'bcr_admin_highlights_v1', { p_state: 'all' });
    expect(rpc).toHaveBeenCalledWith('bcr_admin_highlights_v1', { p_state: 'all' });
  });
});
