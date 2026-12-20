import { describe, expect, it } from 'vitest';
import { readConfig } from './config';

const url = 'https://tfhofsevbgrdeypryuqk.supabase.co';
describe('readConfig', () => {
  it('accepte le staging et une clé publiable', () =>
    expect(readConfig({ VITE_SUPABASE_URL: url + '/', VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_x' }).url).toBe(url));
  it('refuse la production', () =>
    expect(() => readConfig({ VITE_SUPABASE_URL: 'https://lzqcugneykyvfzttbjdm.supabase.co', VITE_SUPABASE_PUBLISHABLE_KEY: 'k' })).toThrow(/Production/));
  it('refuse une clé secrète', () =>
    expect(() => readConfig({ VITE_SUPABASE_URL: url, VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_secret_x' })).toThrow());
  it('refuse une adresse non Supabase', () =>
    expect(() => readConfig({ VITE_SUPABASE_URL: 'https://evil.example', VITE_SUPABASE_PUBLISHABLE_KEY: 'k' })).toThrow());
});
