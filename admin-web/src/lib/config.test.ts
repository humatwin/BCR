/// <reference types="node" />
import { describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';
import { readConfig } from './config';

const production = 'https://lzqcugneykyvfzttbjdm.supabase.co';
const url = 'https://tfhofsevbgrdeypryuqk.supabase.co';
describe('readConfig', () => {
  it('accepte le staging et une clé publiable', () =>
    expect(readConfig({ VITE_SUPABASE_URL: url + '/', VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_x' }).url).toBe(url));
  it('accepte la production et nomme chaque environnement', () => {
    const key = 'sb_publishable_x';
    expect(readConfig({ VITE_SUPABASE_URL: production, VITE_SUPABASE_PUBLISHABLE_KEY: key }).environment).toBe('Production');
    expect(readConfig({ VITE_SUPABASE_URL: url, VITE_SUPABASE_PUBLISHABLE_KEY: key }).environment).toBe('Staging');
  });
  it('refuse un autre projet Supabase', () =>
    expect(() => readConfig({ VITE_SUPABASE_URL: 'https://aaaaaaaaaaaaaaaaaaaa.supabase.co', VITE_SUPABASE_PUBLISHABLE_KEY: 'k' })).toThrow());
  it('met en ligne la production, avec des en-têtes qui ne permettent qu\'elle', () => {
    expect(readFileSync('.env.production', 'utf8')).toContain(`VITE_SUPABASE_URL=${production}\n`);
    const hosts = readFileSync('public/_headers', 'utf8').match(/https:\/\/[a-z0-9]+\.supabase\.co/g) ?? [];
    expect(new Set(hosts)).toEqual(new Set([production]));
  });
  it('refuse une clé secrète', () =>
    expect(() => readConfig({ VITE_SUPABASE_URL: url, VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_secret_x' })).toThrow());
  it('refuse une adresse non Supabase', () =>
    expect(() => readConfig({ VITE_SUPABASE_URL: 'https://evil.example', VITE_SUPABASE_PUBLISHABLE_KEY: 'k' })).toThrow());
});
