import { describe, expect, it } from 'vitest';
import { fresh, gameWon, matchOver, minus, point, youtubeId, type Score } from './score';

const at = (a: number, b: number, ga = 0, gb = 0): Score => ({ score_a: a, score_b: b, games_a: ga, games_b: gb, server: null });

describe('règles de manche', () => {
  it('21 avec 2 points d’écart, 30 au plus', () => {
    expect(gameWon(21, 19)).toBe(true);
    expect(gameWon(21, 20)).toBe(false);
    expect(gameWon(22, 20)).toBe(true);
    expect(gameWon(29, 28)).toBe(false);
    expect(gameWon(30, 29)).toBe(true);
    expect(gameWon(20, 0)).toBe(false);
  });
});

describe('point', () => {
  it('ajoute le point et donne le service', () => {
    const r = point(fresh(), 'b');
    expect(r.next).toEqual({ ...fresh(), score_b: 1, server: 'b' });
    expect(r.gameEnded).toBe(false);
  });
  it('termine la manche à 21-19 et repart à 0', () => {
    const r = point(at(20, 19), 'a');
    expect(r.gameEnded).toBe(true);
    expect(r.next).toEqual({ score_a: 0, score_b: 0, games_a: 1, games_b: 0, server: 'a' });
  });
  it('prolongation : 20-20 puis 21-20 ne termine pas', () => {
    expect(point(at(20, 20), 'a').gameEnded).toBe(false);
  });
  it('29-29 : le point suivant gagne', () => {
    const r = point(at(29, 29, 1, 1), 'b');
    expect(r.gameEnded).toBe(true);
    expect(matchOver(r.next)).toBe('b');
  });
  it('match terminé : plus de point', () => {
    const done = at(0, 0, 2, 1);
    expect(point(done, 'b').next).toBe(done);
  });
});

describe('correction', () => {
  it('retire un point sans descendre sous 0', () => {
    expect(minus(at(3, 0), 'a').score_a).toBe(2);
    expect(minus(at(0, 0), 'b').score_b).toBe(0);
  });
});

describe('youtubeId', () => {
  it('reconnaît les adresses YouTube', () => {
    expect(youtubeId('dQw4w9WgXcQ')).toBe('dQw4w9WgXcQ');
    expect(youtubeId('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=3')).toBe('dQw4w9WgXcQ');
    expect(youtubeId('https://youtube.com/live/dQw4w9WgXcQ?si=x')).toBe('dQw4w9WgXcQ');
    expect(youtubeId('https://youtu.be/dQw4w9WgXcQ')).toBe('dQw4w9WgXcQ');
  });
  it('refuse le reste', () => {
    expect(youtubeId('https://evil.example/watch?v=dQw4w9WgXcQ')).toBeNull();
    expect(youtubeId('http://youtu.be/dQw4w9WgXcQ')).toBeNull();
    expect(youtubeId('')).toBeNull();
  });
});
