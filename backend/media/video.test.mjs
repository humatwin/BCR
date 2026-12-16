import test from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdtemp, rm, writeFile, readFile, access } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import sharp from 'sharp'
import { renderClip, probe, createVideoWorker, VideoRejection, VIDEO } from './video.mjs'
import { WatermarkUnavailable } from './processing.mjs'

// Vraies vidéos de synthèse fabriquées par ffmpeg (aucune personne filmée, aucun réseau).
const dir = await mkdtemp(join(tmpdir(), 'bcr-video-test-'))
test.after(() => rm(dir, { recursive: true, force: true }))
function make(name, args) {
  const path = join(dir, name)
  const result = spawnSync('ffmpeg', ['-hide_banner', '-v', 'error', '-y', ...args, path])
  assert.equal(result.status, 0, String(result.stderr))
  return path
}
// Terrain gris 1280×720 avec une bande blanche à chaque bord, son à 440 Hz, métadonnées privées.
const court = make('court.mp4', ['-f', 'lavfi', '-i', 'color=c=gray:s=1280x720:r=30:d=20',
  '-f', 'lavfi', '-i', 'sine=frequency=440:duration=20',
  '-vf', 'drawbox=x=0:y=0:w=40:h=720:color=white:t=fill,drawbox=x=1240:y=0:w=40:h=720:color=white:t=fill',
  '-metadata', 'title=Nom privé', '-metadata', 'location=+45.5017-073.5673/', '-metadata', 'comment=appareil 1234',
  '-c:v', 'libx264', '-preset', 'ultrafast', '-c:a', 'aac', '-shortest'])
const phone = make('phone.mov', ['-f', 'lavfi', '-i', 'color=c=gray:s=720x1280:r=30:d=8', '-c:v', 'libx264', '-preset', 'ultrafast'])
const tiny = make('tiny.mkv', ['-f', 'lavfi', '-i', 'color=c=gray:s=320x240:r=30:d=10', '-c:v', 'libx264', '-preset', 'ultrafast'])
const sound = make('sound.m4a', ['-f', 'lavfi', '-i', 'sine=frequency=440:duration=10', '-c:a', 'aac'])
const text = join(dir, 'text.mp4')
await writeFile(text, 'ceci n’est pas une vidéo')
const limits = { maxClipBytes: 52428800, maxPosterBytes: 1048576 }

async function frameAt(bytes, seconds) {
  const clip = join(dir, `frame-${Math.random()}.mp4`)
  await writeFile(clip, bytes)
  const out = spawnSync('ffmpeg', ['-v', 'error', '-ss', String(seconds), '-i', clip, '-frames:v', '1', '-f', 'image2pipe', '-c:v', 'png', '-'])
  assert.equal(out.status, 0)
  return out.stdout
}
async function spread(png, region) {
  const zone = await sharp(png).extract(region).png().toBuffer()
  return Math.max(...(await sharp(zone).stats()).channels.slice(0, 3).map(c => c.stdev))
}
async function pixel(png, x, y) {
  const { data } = await sharp(png).extract({ left: x, top: y, width: 1, height: 1 }).raw().toBuffer({ resolveWithObject: true })
  return data[0]
}

test('extrait vertical : 1080×1920, durée exacte, son, terrain entier, logo, aucune métadonnée', async () => {
  const input = await probe(court)
  assert.equal(input.tags.title, 'Nom privé')
  const { clip, poster, durationMs } = await renderClip(court, { startMs: 2000, endMs: 8000, declaredMs: 20000, ...limits })
  const path = join(dir, 'out.mp4')
  await writeFile(path, clip)
  const out = await probe(path)
  assert.equal(out.width, VIDEO.width)
  assert.equal(out.height, VIDEO.height)
  assert.equal(out.codec, 'h264')
  assert.ok(out.hasAudio, 'son conservé')
  assert.ok(Math.abs(durationMs - 6000) <= 150, `durée ${durationMs}`)
  for (const key of ['title', 'location', 'comment', 'encoder']) assert.equal(out.tags[key], undefined, key)
  // Lecture progressive : l'index (moov) précède les images (mdat).
  assert.ok(clip.indexOf('moov') < clip.indexOf('mdat'), 'faststart')
  assert.ok(clip.length < 6 * 1024 * 1024, `poids ${clip.length}`)
  const png = await frameAt(clip, 3)
  // Terrain entier : les deux bandes blanches des bords restent visibles au centre de l'image.
  assert.ok(await pixel(png, 12, 960) > 200, 'bord gauche conservé')
  assert.ok(await pixel(png, 1067, 960) > 200, 'bord droit conservé')
  assert.ok(await pixel(png, 540, 960) < 160, 'centre gris')
  // Logo en bas à droite, sur le fond flouté ; le haut du fond reste uni.
  assert.ok(await spread(png, { left: 780, top: 1620, width: 300, height: 300 }) > 5, 'logo')
  assert.ok(await spread(png, { left: 400, top: 40, width: 280, height: 200 }) < 3, 'fond uni')
  const meta = await sharp(poster).metadata()
  assert.equal(meta.format, 'webp')
  assert.equal(meta.width, VIDEO.poster.width)
  assert.equal(meta.height, VIDEO.poster.height)
  assert.equal(meta.exif, undefined)
  assert.ok(poster.length <= limits.maxPosterBytes)
})

test('source déjà verticale (téléphone) : même format de sortie', async () => {
  const { clip } = await renderClip(phone, { startMs: 0, endMs: 5000, declaredMs: 8000, ...limits })
  const path = join(dir, 'phone-out.mp4')
  await writeFile(path, clip)
  const out = await probe(path)
  assert.deepEqual([out.width, out.height, out.hasAudio], [1080, 1920, false])
})

test('refus définitifs : illisible, sans image, trop petite, durée ou plage incohérente, trop lourd', async () => {
  const code = async (path, job) => {
    try { await renderClip(path, { ...limits, ...job }); return 'accepté' }
    catch (failure) { assert.ok(failure instanceof VideoRejection, failure.message); return failure.code }
  }
  assert.equal(await code(text, { startMs: 0, endMs: 5000, declaredMs: 10000 }), 'source_unreadable')
  assert.equal(await code(sound, { startMs: 0, endMs: 5000, declaredMs: 10000 }), 'source_unreadable')
  assert.equal(await code(join(dir, 'absent.mp4'), { startMs: 0, endMs: 5000, declaredMs: 10000 }), 'source_unreadable')
  assert.equal(await code(tiny, { startMs: 0, endMs: 5000, declaredMs: 10000 }), 'source_too_small')
  assert.equal(await code(court, { startMs: 0, endMs: 5000, declaredMs: 30000 }), 'source_mismatch')
  assert.equal(await code(court, { startMs: 16000, endMs: 25000, declaredMs: 20000 }), 'clip_out_of_range')
  assert.equal(await code(court, { startMs: 0, endMs: 5000, declaredMs: 20000, maxClipBytes: 1000 }), 'output_too_large')
})

// Faux client Supabase : journalise les appels, réponses choisies par le test.
function fakeAdmin(answers = {}) {
  const calls = []
  const admin = {
    calls,
    rpc: async (name, args) => {
      calls.push(['rpc', name, args])
      const answer = answers[name]
      return typeof answer === 'function' ? answer(args) : (answer ?? { data: { ok: true } })
    },
    storage: { from: bucket => ({
      upload: async (key, bytes, options) => { calls.push(['upload', bucket, key, options.contentType, bytes.length]); return answers.upload ?? {} },
      remove: async keys => { calls.push(['remove', bucket, ...keys]); return answers.remove ?? {} }
    }) }
  }
  return admin
}
const ids = { clip: '11111111-1111-4111-8111-111111111111', rec: '22222222-2222-4222-8222-222222222222' }
const task = (extra = {}) => ({ id: ids.clip, recording: ids.rec, file: ids.rec + '.mp4', duration_ms: 20000,
  start_ms: 2000, end_ms: 8000, attempt: 1, clip: ids.clip + '/clip.mp4', poster: ids.clip + '/poster.webp',
  max_clip_bytes: 52428800, max_poster_bytes: 1048576, ...extra })
const claim = items => ({ bcr_video_claim_v1: { data: { ok: true, items } } })
const names = admin => admin.calls.map(c => c[0] === 'rpc' ? c[1] + (c[2].p_code ? ':' + c[2].p_code : '') : c[0])

test('service : extrait réel déposé puis attesté, source lue sur place', async () => {
  const recordings = await mkdtemp(join(dir, 'rec-'))
  await writeFile(join(recordings, ids.rec + '.mp4'), await readFile(court))
  const admin = fakeAdmin(claim([task()]))
  const worker = createVideoWorker({ env: { BCR_RECORDINGS_DIR: recordings }, admin })
  assert.deepEqual(await worker.process(2), { claimed: 1, ready: 1, rejected: 0, failed: 0 })
  assert.deepEqual(names(admin), ['bcr_video_claim_v1', 'upload', 'upload', 'bcr_video_ready_v1'])
  assert.deepEqual(admin.calls[1].slice(1, 4), ['bcr-clips', ids.clip + '/clip.mp4', 'video/mp4'])
  assert.deepEqual(admin.calls[2].slice(1, 4), ['bcr-clips', ids.clip + '/poster.webp', 'image/webp'])
})

test('service : reprises, refus et protections', async () => {
  const recordings = await mkdtemp(join(dir, 'rec-'))
  const env = { BCR_RECORDINGS_DIR: recordings }
  const fast = async () => ({ clip: Buffer.from('mp4'), poster: Buffer.from('webp') })
  // Fichier pas encore copié : reprise, puis refus clair à la cinquième tentative.
  let admin = fakeAdmin(claim([task()]))
  assert.equal((await createVideoWorker({ env, admin, render: fast }).process()).failed, 1)
  assert.deepEqual(names(admin), ['bcr_video_claim_v1', 'bcr_video_fail_v1:source_unavailable'])
  admin = fakeAdmin(claim([task({ attempt: 5 })]))
  assert.equal((await createVideoWorker({ env, admin, render: fast }).process()).rejected, 1)
  assert.deepEqual(names(admin), ['bcr_video_claim_v1', 'remove', 'bcr_video_reject_v1:source_missing'])
  await writeFile(join(recordings, ids.rec + '.mp4'), 'x')
  // Refus du découpage : fichiers retirés avant l'enregistrement du refus.
  admin = fakeAdmin(claim([task()]))
  await createVideoWorker({ env, admin, render: async () => { throw new VideoRejection('source_mismatch') } }).process()
  assert.deepEqual(names(admin), ['bcr_video_claim_v1', 'remove', 'bcr_video_reject_v1:source_mismatch'])
  // Logo indisponible : jamais d'extrait sans logo, nouvel essai.
  admin = fakeAdmin(claim([task()]))
  await createVideoWorker({ env, admin, render: async () => { throw new WatermarkUnavailable() } }).process()
  assert.deepEqual(names(admin), ['bcr_video_claim_v1', 'bcr_video_fail_v1:watermark_unavailable'])
  // Erreur imprévue de ffmpeg : nouvel essai.
  admin = fakeAdmin(claim([task()]))
  await createVideoWorker({ env, admin, render: async () => { throw new Error('ffmpeg') } }).process()
  assert.deepEqual(names(admin), ['bcr_video_claim_v1', 'bcr_video_fail_v1:processing_error'])
  // Storage indisponible.
  admin = fakeAdmin({ ...claim([task()]), upload: { error: { status: 503 } } })
  await createVideoWorker({ env, admin, render: fast }).process()
  assert.deepEqual(names(admin), ['bcr_video_claim_v1', 'upload', 'bcr_video_fail_v1:storage_unavailable'])
  // Attestation refusée (suppression simultanée) : aucun fichier orphelin.
  admin = fakeAdmin({ ...claim([task()]), bcr_video_ready_v1: { data: { ok: false, code: 'role_denied' } } })
  await createVideoWorker({ env, admin, render: fast }).process()
  assert.deepEqual(names(admin), ['bcr_video_claim_v1', 'upload', 'upload', 'bcr_video_ready_v1', 'remove', 'bcr_video_fail_v1:storage_unavailable'])
  // Tâche incohérente (chemin hors du dossier, autre enregistrement) : rien n'est lu ni écrit.
  for (const bad of [task({ file: '../' + ids.rec + '.mp4' }), task({ file: ids.clip + '.mp4' }), task({ clip: 'autre/clip.mp4' })]) {
    admin = fakeAdmin(claim([bad]))
    assert.equal((await createVideoWorker({ env, admin, render: fast }).process()).failed, 1)
    assert.deepEqual(names(admin), ['bcr_video_claim_v1'])
  }
  assert.throws(() => createVideoWorker({ env: { BCR_RECORDINGS_DIR: 'relatif' }, admin }), /absolu/)
})

test('effacement des sources et nettoyage des extraits supprimés', async () => {
  const recordings = await mkdtemp(join(dir, 'rec-'))
  const file = join(recordings, ids.rec + '.mkv')
  await writeFile(file, 'source')
  const other = '33333333-3333-4333-8333-333333333333'
  let admin = fakeAdmin({ bcr_video_sources_due_v1: { data: { ok: true, items: [
    { id: ids.rec, file: ids.rec + '.mkv' },          // présent : effacé
    { id: other, file: other + '.mp4' },              // déjà absent : compté comme effacé
    { id: other, file: ids.rec + '.mp4' } ] } } })    // incohérent : ignoré
  const worker = createVideoWorker({ env: { BCR_RECORDINGS_DIR: recordings }, admin })
  assert.deepEqual(await worker.purgeSources(), { attempted: 3, purged: 2 })
  await assert.rejects(access(file))
  assert.deepEqual(names(admin), ['bcr_video_sources_due_v1', 'bcr_video_source_purged_v1', 'bcr_video_source_purged_v1'])
  admin = fakeAdmin({ bcr_video_cleanup_v1: { data: { ok: true, items: [{ id: ids.clip, clip: ids.clip + '/clip.mp4', poster: ids.clip + '/poster.webp' }] } },
    bcr_video_clip_purge_v1: { data: { ok: true, state: 'deleted' } } })
  assert.deepEqual(await createVideoWorker({ env: { BCR_RECORDINGS_DIR: recordings }, admin }).cleanup(), { attempted: 1, deleted: 1 })
  assert.deepEqual(admin.calls[1], ['remove', 'bcr-clips', ids.clip + '/clip.mp4', ids.clip + '/poster.webp'])
})
