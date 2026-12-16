import { spawn } from 'node:child_process'
import { mkdtemp, rm, readFile, writeFile, stat, unlink } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { isAbsolute, join, resolve, sep } from 'node:path'
import { createClient } from '@supabase/supabase-js'
import sharp from 'sharp'
import { markLayer, WatermarkUnavailable } from './processing.mjs'

// Étape 12. Chaîne de montage des shorts : un enregistrement de live (copie locale faite par OBS
// pendant la diffusion YouTube) devient un extrait vertical 9:16 avec le logo BCR et une image d'aperçu.
// ffmpeg (logiciel libre) fait le découpage. La source n'est jamais copiée ailleurs que dans le dossier
// temporaire de travail, effacé après chaque extrait, et elle est elle-même effacée à son échéance.

export const VIDEO = Object.freeze({
  width: 1080, height: 1920,      // format vertical des shorts, Reels et TikTok
  fps: 30,
  poster: { width: 540, height: 960 },
  minLong: 640, minShort: 360,    // image source minimale (640×360 ou 360×640)
  crf: 23, maxrate: '4M', bufsize: '8M', audio: '128k',
  toleranceMs: 2000,              // écart permis entre la durée déclarée et celle du fichier
  timeoutMs: 10 * 60 * 1000       // ffmpeg arrêté au-delà
})

// Refus définitif : la base enregistre la raison, l'administrateur la voit.
export class VideoRejection extends Error {
  constructor(code) { super(code); this.code = code }
}

function run(command, args, { timeoutMs = VIDEO.timeoutMs, maxOutput = 1 << 20 } = {}) {
  return new Promise((done, failed) => {
    // Aucun shell : les arguments ne sont jamais interprétés.
    const child = spawn(command, args, { stdio: ['ignore', 'pipe', 'pipe'] })
    let stdout = '', stderr = ''
    const timer = setTimeout(() => child.kill('SIGKILL'), timeoutMs)
    child.stdout.on('data', chunk => { if (stdout.length < maxOutput) stdout += chunk })
    child.stderr.on('data', chunk => { if (stderr.length < 8192) stderr += chunk })
    child.on('error', error => { clearTimeout(timer); failed(error) })
    child.on('close', (code, signal) => {
      clearTimeout(timer)
      if (code === 0) done({ stdout, stderr })
      else failed(Object.assign(new Error(`${command} a échoué`), { code, signal, stderr }))
    })
  })
}

/** Lecture de l'en-tête par ffprobe. Refus si le fichier est illisible ou sans image. */
export async function probe(path) {
  let info
  try {
    const { stdout } = await run('ffprobe', ['-v', 'error', '-print_format', 'json', '-show_format', '-show_streams', '--', path],
      { timeoutMs: 60_000 })
    info = JSON.parse(stdout)
  } catch { throw new VideoRejection('source_unreadable') }
  const video = info.streams?.find(s => s.codec_type === 'video' && !(s.disposition?.attached_pic))
  const durationMs = Math.round(Number(info.format?.duration) * 1000)
  if (!video || !Number.isFinite(durationMs) || durationMs <= 0 || !(video.width > 0) || !(video.height > 0))
    throw new VideoRejection('source_unreadable')
  const rotation = Math.abs(Number(video.side_data_list?.find(d => d.rotation != null)?.rotation ?? video.tags?.rotate ?? 0)) % 180
  const [width, height] = rotation === 90 ? [video.height, video.width] : [video.width, video.height]
  return { durationMs, width, height, codec: video.codec_name,
    hasAudio: info.streams.some(s => s.codec_type === 'audio'), tags: info.format?.tags ?? {} }
}

/**
 * Découpe un extrait vertical depuis un enregistrement.
 * Fond : la même image agrandie et floutée, pour garder tout le terrain visible au centre.
 * @returns {Promise<{clip:Buffer, poster:Buffer, durationMs:number}>}
 * @throws {VideoRejection|WatermarkUnavailable}
 */
export async function renderClip(sourcePath, { startMs, endMs, declaredMs, maxClipBytes, maxPosterBytes }) {
  const source = await probe(sourcePath)
  if (Math.abs(source.durationMs - declaredMs) > Math.max(VIDEO.toleranceMs, declaredMs * 0.01))
    throw new VideoRejection('source_mismatch')
  if (Math.max(source.width, source.height) < VIDEO.minLong || Math.min(source.width, source.height) < VIDEO.minShort)
    throw new VideoRejection('source_too_small')
  if (startMs < 0 || endMs <= startMs || endMs > source.durationMs + 500) throw new VideoRejection('clip_out_of_range')

  const work = await mkdtemp(join(tmpdir(), 'bcr-clip-'))
  try {
    const logo = join(work, 'logo.png'), output = join(work, 'clip.mp4'), frame = join(work, 'frame.png')
    await writeFile(logo, await markLayer(VIDEO.width, VIDEO.height))
    const { width: W, height: H, fps } = VIDEO
    const filter = [
      `[0:v]fps=${fps},split=2[a][b]`,
      // Fond calculé en petit (270×480) puis agrandi : flou marqué pour peu de calcul.
      `[a]scale=${W / 4}:${H / 4}:force_original_aspect_ratio=increase,crop=${W / 4}:${H / 4},gblur=sigma=10,scale=${W}:${H},eq=brightness=-0.06[bg]`,
      `[b]scale=${W}:${H}:force_original_aspect_ratio=decrease:force_divisible_by=2,setsar=1[fg]`,
      `[bg][fg]overlay=(W-w)/2:(H-h)/2[v]`,
      `[v][1:v]overlay=0:0,format=yuv420p[out]`
    ].join(';')
    try {
      await run('ffmpeg', ['-hide_banner', '-nostdin', '-v', 'error', '-y',
        '-ss', (startMs / 1000).toFixed(3), '-t', ((endMs - startMs) / 1000).toFixed(3), '-i', sourcePath,
        '-i', logo,
        '-filter_complex', filter, '-map', '[out]', '-map', '0:a:0?',
        '-c:v', 'libx264', '-preset', 'veryfast', '-profile:v', 'high', '-crf', String(VIDEO.crf),
        '-maxrate', VIDEO.maxrate, '-bufsize', VIDEO.bufsize, '-g', String(fps * 2),
        '-c:a', 'aac', '-b:a', VIDEO.audio, '-ac', '2', '-ar', '48000',
        // Aucune métadonnée de la source : titre, date, appareil, position, chapitres.
        '-map_metadata', '-1', '-map_chapters', '-1', '-fflags', '+bitexact',
        '-flags:v', '+bitexact', '-flags:a', '+bitexact',
        '-movflags', '+faststart', '-threads', '2', '-f', 'mp4', output])
    } catch { throw new VideoRejection('source_unreadable') }
    const size = (await stat(output)).size
    if (size > maxClipBytes) throw new VideoRejection('output_too_large')
    const result = await probe(output)
    if (result.width !== W || result.height !== H || result.codec !== 'h264') throw new Error('Sortie inattendue')
    // Aperçu : image du milieu de l'extrait, logo déjà présent.
    await run('ffmpeg', ['-hide_banner', '-nostdin', '-v', 'error', '-y', '-ss', (result.durationMs / 2000).toFixed(3),
      '-i', output, '-frames:v', '1', '-f', 'image2', '-c:v', 'png', frame], { timeoutMs: 60_000 })
    let poster
    for (let quality = 80; quality >= 40 && !poster; quality -= 10) {
      const bytes = await sharp(await readFile(frame)).resize(VIDEO.poster.width, VIDEO.poster.height).webp({ quality }).toBuffer()
      if (bytes.length <= maxPosterBytes) poster = bytes
    }
    if (!poster) throw new VideoRejection('output_too_large')
    return { clip: await readFile(output), poster, durationMs: result.durationMs }
  } finally {
    await rm(work, { recursive: true, force: true })
  }
}

const uuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/
const sourceFile = /^([a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})\.(mp4|mov|mkv)$/

// Chemin d'un enregistrement, toujours à l'intérieur du dossier configuré.
function locate(dir, file) {
  if (!sourceFile.test(file)) throw new Error('Nom de fichier inattendu')
  const root = resolve(dir), path = resolve(root, file)
  if (!path.startsWith(root + sep)) throw new Error('Chemin hors du dossier')
  return path
}

/**
 * Service de découpage, à lancer sur la machine qui reçoit les enregistrements (`node server.mjs clips`).
 * BCR_RECORDINGS_DIR : dossier des enregistrements déposés sous le nom renvoyé par bcr_video_recording_v1.
 */
export function createVideoWorker({ env = process.env, transport = fetch, log = () => {}, admin = null,
  render = renderClip } = {}) {
  const dir = env.BCR_RECORDINGS_DIR
  if (!dir || !isAbsolute(dir)) throw new Error('BCR_RECORDINGS_DIR requis (chemin absolu)')
  if (!admin) {
    const { BCR_SUPABASE_URL: url, BCR_STORAGE_SECRET: secret } = env
    if (!url || !secret?.startsWith('sb_secret_') || new URL(url).protocol !== 'https:' || new URL(url).origin !== url)
      throw new Error('Configuration serveur Storage requise')
    admin = createClient(url, secret, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
      global: { fetch: transport } })
  }
  const bucket = () => admin.storage.from('bcr-clips')

  async function processOne(item) {
    const report = (event, code) => log({ event: 'bcr.video.clip', ok: event === 'ready', code })
    const match = sourceFile.exec(item.file ?? '')
    if (!uuid.test(item.id) || !uuid.test(item.recording) || !match || match[1] !== item.recording ||
        item.clip !== item.id + '/clip.mp4' || item.poster !== item.id + '/poster.webp' ||
        !Number.isInteger(item.start_ms) || !Number.isInteger(item.end_ms) || !Number.isInteger(item.duration_ms) ||
        !Number.isInteger(item.max_clip_bytes) || !Number.isInteger(item.max_poster_bytes))
      throw new Error('Tâche inattendue')
    const fail = async code => {
      await admin.rpc('bcr_video_fail_v1', { p_clip: item.id, p_code: code })
      report('fail', code)
      return 'failed'
    }
    const reject = async code => {
      // Retirer d'abord les fichiers : la base vérifie leur absence avant d'enregistrer le refus.
      const removed = await bucket().remove([item.clip, item.poster])
      if (removed.error) return fail('storage_unavailable')
      const result = await admin.rpc('bcr_video_reject_v1', { p_clip: item.id, p_code: code })
      if (result.error || result.data?.ok !== true) return fail('storage_unavailable')
      report('reject', code)
      return 'rejected'
    }
    const path = locate(dir, item.file)
    try { await stat(path) }
    catch {
      // Le fichier peut ne pas être encore copié : reprise, puis refus clair à la dernière tentative.
      return item.attempt >= 5 ? reject('source_missing') : fail('source_unavailable')
    }
    let output
    try {
      output = await render(path, { startMs: item.start_ms, endMs: item.end_ms, declaredMs: item.duration_ms,
        maxClipBytes: item.max_clip_bytes, maxPosterBytes: item.max_poster_bytes })
    } catch (failure) {
      if (failure instanceof VideoRejection) return reject(failure.code)
      return fail(failure instanceof WatermarkUnavailable ? 'watermark_unavailable' : 'processing_error')
    }
    for (const [key, bytes, type] of [[item.clip, output.clip, 'video/mp4'], [item.poster, output.poster, 'image/webp']]) {
      if (!Buffer.isBuffer(bytes)) return fail('processing_error')
      // upsert : une reprise après un échec partiel réécrit simplement les mêmes chemins.
      const uploaded = await bucket().upload(key, bytes, { contentType: type, upsert: true, cacheControl: '3600' })
      if (uploaded.error) return fail('storage_unavailable')
    }
    const ready = await admin.rpc('bcr_video_ready_v1', { p_clip: item.id })
    if (ready.error || ready.data?.ok !== true) {
      // Suppression simultanée possible : ne laisser aucun fichier orphelin.
      await bucket().remove([item.clip, item.poster])
      return fail('storage_unavailable')
    }
    report('ready')
    return 'ready'
  }

  async function processBatch(limit = 2) {
    const { data, error } = await admin.rpc('bcr_video_claim_v1', { p_limit: limit })
    if (error || data?.ok !== true || !Array.isArray(data.items)) throw new Error('File indisponible')
    const outcome = { claimed: data.items.length, ready: 0, rejected: 0, failed: 0 }
    // Un extrait à la fois : ffmpeg occupe déjà deux cœurs.
    for (const item of data.items) {
      try { outcome[await processOne(item)]++ }
      catch {
        outcome.failed++
        log({ event: 'bcr.video.clip', ok: false, code: 'processing_error' })
      }
    }
    return outcome
  }

  // Effacement des sources échues ou terminées. Un fichier déjà absent compte comme effacé.
  async function purgeSources() {
    const { data, error } = await admin.rpc('bcr_video_sources_due_v1', { p_limit: 20 })
    if (error || data?.ok !== true || !Array.isArray(data.items)) throw new Error('Liste indisponible')
    let purged = 0
    for (const item of data.items) {
      try {
        const match = sourceFile.exec(item.file ?? '')
        if (!match || match[1] !== item.id) throw new Error('Cible inattendue')
        try { await unlink(locate(dir, item.file)) }
        catch (failure) { if (failure.code !== 'ENOENT') throw failure }
        const done = await admin.rpc('bcr_video_source_purged_v1', { p_recording: item.id })
        if (done.error || done.data?.ok !== true) throw new Error('Effacement non enregistré')
        purged++
      } catch { log({ event: 'bcr.video.source', ok: false, code: 'purge_pending' }) }
    }
    return { attempted: data.items.length, purged }
  }

  // Suppression définitive des extraits demandée par l'administrateur.
  async function cleanup() {
    const { data, error } = await admin.rpc('bcr_video_cleanup_v1', { p_limit: 20 })
    if (error || data?.ok !== true || !Array.isArray(data.items)) throw new Error('Nettoyage indisponible')
    let deleted = 0
    for (const task of data.items) {
      try {
        if (!uuid.test(task.id) || task.clip !== task.id + '/clip.mp4' || task.poster !== task.id + '/poster.webp')
          throw new Error('Cible inattendue')
        const removed = await bucket().remove([task.clip, task.poster])
        if (removed.error) throw new Error('Retrait incomplet')
        const result = await admin.rpc('bcr_video_clip_purge_v1', { p_clip: task.id })
        if (result.error || result.data?.state !== 'deleted') throw new Error('Fichiers encore présents')
        deleted++
      } catch { log({ event: 'bcr.video.cleanup', ok: false, code: 'cleanup_pending' }) }
    }
    return { attempted: data.items.length, deleted }
  }

  return { process: processBatch, purgeSources, cleanup }
}
