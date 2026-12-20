// Vérifie que les fichiers 31 à 36 contiennent, à l'octet près, le SQL enregistré sur staging.
// Lancer : node --test db/tests/31_36_integrity.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

const dir = new URL('../backend/', import.meta.url);
const marker = '-- ---- SQL appliqué ----\n';
const expected = {
  '31_claim_abc_order.sql': ['84ad9a112c29ed534db51486a584354b'],
  '32_analyst_access.sql': ['55223d1cf5e7b5abad9eab628c29e20f'],
  '33_announcement_photos.sql': ['3bf389cc8391acaef821e7b2268c0500'],
  '34_highlight_publish.sql': ['ad139aa1e1e582b42a60fe035dd9cd21'],
  '35_highlight_update.sql': ['e2492213399660467923a8446779c853'],
  '36_staging_cron_upcoming.sql': ['7d188557c6117e24b09d7a258ab9f9b2', 39],
};

for (const [file, [hash, length]] of Object.entries(expected)) {
  test(file, () => {
    const text = readFileSync(new URL(file, dir), 'utf8');
    const at = text.indexOf(marker);
    assert.ok(at > 0, 'marqueur absent');
    let body = Buffer.from(text.slice(at + marker.length), 'utf8');
    if (length) body = body.subarray(0, length);
    assert.equal(createHash('md5').update(body).digest('hex'), hash);
  });
}

test('36 ne vise que staging', () => {
  const text = readFileSync(new URL('36_staging_cron_upcoming.sql', dir), 'utf8');
  assert.match(text, /STAGING SEULEMENT/);
  assert.match(text, /cron\.schedule\('bcr-staging-upcoming-14d','40 10 \* \* \*','select bcr_sync\.upcoming_refresh\(14\);'\)/);
});

test('rollbacks présents et protégés', () => {
  for (const f of ['31_claim_abc_order','32_analyst_access','33_announcement_photos','34_highlight_publish','35_highlight_update','36_staging_cron_upcoming']) {
    const text = readFileSync(new URL(`../rollback/${f}.down.sql`, import.meta.url), 'utf8');
    assert.ok(text.length > 50, f);
  }
  for (const f of ['32_analyst_access','33_announcement_photos','34_highlight_publish']) {
    const text = readFileSync(new URL(`../rollback/${f}.down.sql`, import.meta.url), 'utf8');
    assert.match(text, /Retrait refusé/, f);
  }
});

test('fonction Edge bcr-media limitée au staging', () => {
  const text = readFileSync(new URL('../../supabase/functions/bcr-media/index.ts', import.meta.url), 'utf8');
  assert.match(text, /base!=='https:\/\/tfhofsevbgrdeypryuqk\.supabase\.co'/);
  assert.match(text, /session_required',401/);
});
