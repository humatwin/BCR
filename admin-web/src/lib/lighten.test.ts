import { describe, expect, it } from 'vitest';
import { plan } from './lighten';

describe('allègement des vidéos', () => {
  it("ramène une capture d'écran d'iPhone à 1080 px et 3 Mbit/s", () => {
    expect(plan({ width: 1290, height: 2796, bitrate: 9_718_342, codec: 'avc' })).toEqual({ width: 1080, height: 2340, bitrate: 3_000_000 });
  });
  it('donne des dimensions paires', () => {
    const p = plan({ width: 1179, height: 2556, bitrate: 9_000_000, codec: 'avc' })!;
    expect([p.width % 2, p.height % 2]).toEqual([0, 0]);
  });
  it('recopie sans perte une vidéo H.264 déjà légère', () => {
    expect(plan({ width: 1080, height: 1920, bitrate: 2_500_000, codec: 'avc' })).toBeNull();
  });
  it('convertit un HEVC sans augmenter son débit', () => {
    expect(plan({ width: 1080, height: 1920, bitrate: 2_000_000, codec: 'hevc' })).toEqual({ width: 1080, height: 1920, bitrate: 2_000_000 });
  });
});
