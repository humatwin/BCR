import { describe, expect, it, vi } from 'vitest';

vi.mock('./supabase', () => ({ config: { url: 'https://tfhofsevbgrdeypryuqk.supabase.co', key: 'k' }, supabase: {} }));
const { checkVideoFile, importBody, importClip } = await import('./media');

describe('import vidéo', () => {
  it("met l'affiche avant le MP4", () => {
    const body = importBody(new Uint8Array([255, 216, 1, 255, 217]), new Uint8Array([9, 9]));
    expect([...body]).toEqual([255, 216, 1, 255, 217, 9, 9]);
  });
  it('accepte un original de plus de 32 Mo, allégé avant l’envoi', () => {
    expect(checkVideoFile({ type: 'video/quicktime', size: 41 * 1024 * 1024 } as File)).toBeNull();
  });
  it('refuse plus de 500 Mo', () => {
    expect(checkVideoFile({ type: 'video/mp4', size: 501 * 1024 * 1024 } as File)).toMatch(/500 Mo/);
  });
  it('n’envoie jamais plus de 32 Mo au service', async () => {
    const f = { type: 'video/mp4', size: 33 * 1024 * 1024 } as File;
    await expect(importClip('11111111-1111-4111-8111-111111111111', f, new Uint8Array(100))).rejects.toThrow(/32 Mo/);
  });
  it('refuse un autre format', () => expect(checkVideoFile({ type: 'image/png', size: 5000 } as File)).toMatch(/MP4/));
  it('accepte un MP4 normal', () => expect(checkVideoFile({ type: 'video/mp4', size: 5_000_000 } as File)).toBeNull());
});
