// Règles du badminton (BWF) pour le tableau du live : manche en 21 points, 2 points d'écart, 30 au plus ;
// match en 2 manches gagnantes. Fonctions pures, testées dans score.test.ts.
export type Side = 'a' | 'b';
export interface Score {
  score_a: number;
  score_b: number;
  games_a: number;
  games_b: number;
  server: Side | null;
}

export const other = (s: Side): Side => (s === 'a' ? 'b' : 'a');

export function gameWon(mine: number, theirs: number): boolean {
  return mine === 30 || (mine >= 21 && mine - theirs >= 2);
}

export function matchOver(s: Score): Side | null {
  if (s.games_a >= 2) return 'a';
  if (s.games_b >= 2) return 'b';
  return null;
}

// Point gagné par `side` : il prend le service ; si la manche est gagnée, elle est comptée et le score repart à 0.
export function point(s: Score, side: Side): { next: Score; gameEnded: boolean } {
  if (matchOver(s)) return { next: s, gameEnded: false };
  const mine = (side === 'a' ? s.score_a : s.score_b) + 1;
  const theirs = side === 'a' ? s.score_b : s.score_a;
  if (gameWon(mine, theirs)) {
    const next = { ...s, score_a: 0, score_b: 0, server: side };
    if (side === 'a') next.games_a += 1;
    else next.games_b += 1;
    return { next, gameEnded: true };
  }
  return { next: { ...s, [side === 'a' ? 'score_a' : 'score_b']: mine, server: side }, gameEnded: false };
}

// Correction manuelle d'un point (jamais sous 0). Ne touche ni aux manches ni au service.
export function minus(s: Score, side: Side): Score {
  const key = side === 'a' ? 'score_a' : 'score_b';
  return { ...s, [key]: Math.max(0, s[key] - 1) };
}

export const fresh = (): Score => ({ score_a: 0, score_b: 0, games_a: 0, games_b: 0, server: null });

// Identifiant d'une vidéo YouTube, comme bcr_app.youtube_id côté serveur (aperçu avant enregistrement).
export function youtubeId(v: string): string | null {
  const t = v.trim();
  if (/^[A-Za-z0-9_-]{11}$/.test(t)) return t;
  const m =
    t.match(/^https:\/\/(?:www\.|m\.)?youtube\.com\/(?:watch\?(?:.*&)?v=|live\/|embed\/|shorts\/)([A-Za-z0-9_-]{11})(?:[?&#/].*)?$/) ??
    t.match(/^https:\/\/youtu\.be\/([A-Za-z0-9_-]{11})(?:[?&#/].*)?$/);
  return m ? m[1] : null;
}
