import { createClient } from '@supabase/supabase-js'
import { pipeline } from 'node:stream/promises'
import { renderVariants, renderClean, Rejection, WatermarkUnavailable } from './processing.mjs'

// Réservé au processus interne des lives. Aucun endpoint vidéo, objet Storage ni fichier local.
// L'analyseur consommateur doit travailler en flux et ne pas archiver les octets.
export async function consumeLiveForAnalysis(source, analyzer, signal) {
  try {
    await pipeline(source, analyzer, { signal })
  } finally {
    source.destroy()
    analyzer.destroy()
  }
}

const uuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/
const sha256 = /^[a-f0-9]{64}$/
const fields = {
  bcr_media_upload_v1: ['p_use','p_mime','p_bytes','p_player','p_sha256'],
  bcr_media_confirm_v1: ['p_media'],
  bcr_media_url_v1: ['p_media','p_download','p_size'],
  bcr_media_delete_v1: ['p_media','p_confirm'],
  // Étape 12 : aperçu d'un extrait vidéo par l'administrateur seul.
  bcr_video_url_v1: ['p_clip','p_part'],
  // Étape 13 : lecture d'un moment fort diffusable, ouverte aux invités.
  bcr_highlight_url_v1: ['p_clip','p_part'],
  // Étape 16 : réservation en lot d'une séance de dépôt (20 photos de galerie au plus).
  bcr_photo_session_reserve_v1: ['p_session','p_items'],
  // Migration 47 : photo achetée, sans logo, rendue à la demande depuis l'original (aucune copie stockée).
  bcr_photo_download_v1: ['p_media'],
  // Migration 49 : achat d'un invité, prouvé par la clé reçue au retour de Stripe (aucune session).
  bcr_photo_guest_download_v1: ['p_media','p_key']
}
const batchSize = 20
// Corps plus grand pour un lot : 20 éléments d'environ 120 octets chacun.
const bodyLimit = action => action === 'bcr_photo_session_reserve_v1' ? 8192 : 2048
const messages = {
  invalid_input: ['Demande invalide.', 'Invalid request.'],
  session_required: ['Reconnecte-toi.', 'Sign in again.'],
  rate_limited: ['Trop de demandes. Réessaie plus tard.', 'Too many requests. Try again later.'],
  cleanup_pending: ['Photo masquée. Suppression à terminer.', 'Photo hidden. Deletion pending.'],
  media_unavailable: ['Service média indisponible.', 'Media service unavailable.']
}
function error(code) {
  const [fr,en] = messages[code]
  return { ok: false, code, message: { fr,en } }
}

function valid(action, input) {
  if (!input || typeof input !== 'object' || Array.isArray(input) ||
      Object.keys(input).some(k => !fields[action].includes(k))) return false
  if (action === 'bcr_photo_session_reserve_v1')
    return typeof input.p_session === 'string' && uuid.test(input.p_session) &&
      Array.isArray(input.p_items) && input.p_items.length >= 1 && input.p_items.length <= batchSize &&
      input.p_items.every(item => item && typeof item === 'object' && !Array.isArray(item) &&
        Object.keys(item).every(k => ['mime','bytes','sha256'].includes(k)) &&
        ['image/jpeg','image/webp','image/png'].includes(item.mime) &&
        Number.isInteger(item.bytes) && item.bytes > 0 && item.bytes <= 20971520 &&
        sha256.test(item.sha256 ?? ''))
  if (action === 'bcr_video_url_v1' || action === 'bcr_highlight_url_v1')
    return typeof input.p_clip === 'string' && uuid.test(input.p_clip) &&
      (!('p_part' in input) || ['clip','poster'].includes(input.p_part))
  if (action === 'bcr_photo_guest_download_v1')
    return typeof input.p_media === 'string' && uuid.test(input.p_media) && sha256.test(input.p_key ?? '')
  if (action === 'bcr_media_upload_v1') {
    return ['avatar','cover','portfolio','player'].includes(input.p_use) &&
      ['image/jpeg','image/webp','image/png'].includes(input.p_mime) &&
      Number.isInteger(input.p_bytes) && input.p_bytes > 0 && input.p_bytes <= 20971520 &&
      (input.p_use === 'player' ? typeof input.p_player === 'string' &&
        input.p_player.startsWith('BCR-') && uuid.test(input.p_player.slice(4)) : input.p_player == null) &&
      // Empreinte SHA-256 du fichier, obligatoire pour les photos de photographe (doublons, étape 6).
      (['portfolio','player'].includes(input.p_use) ? sha256.test(input.p_sha256 ?? '') :
        input.p_sha256 == null || sha256.test(input.p_sha256))
  }
  return typeof input.p_media === 'string' && uuid.test(input.p_media) &&
    ['p_download','p_confirm'].every(k => !(k in input) || typeof input[k] === 'boolean') &&
    // Étape 7 : vignette ou grande version. La vignette ne se télécharge pas.
    (!('p_size' in input) || (['thumb','large'].includes(input.p_size) &&
      !(input.p_size === 'thumb' && input.p_download === true)))
}

// À instancier exclusivement sur le serveur. Les RPC de décision reçoivent le JWT utilisateur.
// Seul le serveur peut signer un aperçu ou terminer une suppression déjà autorisée.
// Sur Cloud Run (K_SERVICE fourni par la plateforme), le processeur est coupé après la réponse :
// le traitement passe alors par la route de réveil bcr_media_process_v1 (tâche pg_cron, migration 48).
export function createMediaService({ env = process.env, transport = fetch, log = () => {},
  processInline = !env.K_SERVICE, render = renderVariants, clean = renderClean } = {}) {
  const { BCR_SUPABASE_URL: url, BCR_PUBLISHABLE_KEY: key, BCR_STORAGE_SECRET: secret } = env
  if (!url || !key?.startsWith('sb_publishable_') || !secret?.startsWith('sb_secret_') ||
      new URL(url).protocol !== 'https:' || new URL(url).origin !== url) {
    throw new Error('Configuration serveur Storage requise')
  }
  const options = {
    auth: { persistSession:false, autoRefreshToken:false, detectSessionInUrl:false },
    global: { fetch: transport }
  }
  const admin = createClient(url,secret,options)

  async function purge(id) {
    const { data: tasks, error: failure } = await admin.rpc('bcr_media_cleanup_v1', { p_media:id })
    if (failure || !Array.isArray(tasks)) throw new Error('Nettoyage indisponible')
    let deleted = 0
    for (const task of tasks) {
      try {
        if (!uuid.test(task.id) || (id && task.id !== id) || task.original !== task.id+'/source' ||
            ![task.id+'/avatar',task.id+'/cover',task.id+'/watermarked'].includes(task.preview) ||
            (task.thumb != null && (task.thumb !== task.id+'/thumb' || task.preview !== task.id+'/watermarked')))
          throw new Error('Cible inattendue')
        // L'API peut être rejouée après un retrait partiel. Ne jamais effacer par SQL.
        const previews = task.thumb ? [task.preview,task.thumb] : [task.preview]
        for (const [bucket,paths] of [['bcr-previews',previews],['bcr-originals',[task.original]]]) {
          const result = await admin.storage.from(bucket).remove(paths)
          if (result.error) throw new Error('Retrait incomplet')
        }
        const result = await admin.rpc('bcr_media_purge_v1',{ p_media:task.id })
        if (result.error || result.data?.state !== 'deleted') throw new Error('Fichiers encore présents')
        deleted++
      } catch {
        log({ event:'bcr.media.cleanup', ok:false, code:'cleanup_pending' })
      }
    }
    return { attempted:tasks.length, deleted }
  }

  // Étape 7. Traitement des originaux confirmés, hors du chemin de la requête.
  // La file est en base (bcr_media_claim_v1) : rejouable, sans cron ni webhook.
  async function processOne(item) {
    const report = (event,code) => log({ event:'bcr.media.process', ok:event==='ready', code })
    const photographer = ['portfolio','player'].includes(item.use)
    if (!uuid.test(item.id) || item.original !== item.id+'/source' ||
        item.preview !== item.id+'/'+(photographer ? 'watermarked' : item.use) ||
        (photographer ? item.thumb !== item.id+'/thumb' : item.thumb != null) ||
        !['avatar','cover','portfolio','player'].includes(item.use)) throw new Error('Tâche inattendue')
    const fail = async code => {
      await admin.rpc('bcr_media_fail_v1',{ p_media:item.id, p_code:code })
      report('fail',code)
      return 'failed'
    }
    const reject = async code => {
      // Retirer d'abord les fichiers : la base vérifie leur absence avant d'enregistrer le refus.
      const previews = photographer ? [item.preview,item.thumb] : [item.preview]
      for (const [bucket,paths] of [['bcr-previews',previews],['bcr-originals',[item.original]]]) {
        const removed = await admin.storage.from(bucket).remove(paths)
        if (removed.error) return fail('storage_unavailable')
      }
      const result = await admin.rpc('bcr_media_reject_v1',{ p_media:item.id, p_code:code })
      if (result.error || result.data?.ok !== true) return fail('storage_unavailable')
      report('reject',code)
      return 'rejected'
    }
    const download = await admin.storage.from('bcr-originals').download(item.original)
    if (download.error) {
      const status = Number(download.error.status ?? download.error.statusCode)
      return [400,404].includes(status) ? reject('upload_missing') : fail('storage_unavailable')
    }
    let variants
    try {
      variants = await render(Buffer.from(await download.data.arrayBuffer()), {
        use:item.use, mime:item.mime, sha256:item.sha256 })
    } catch (failure) {
      if (failure instanceof Rejection) return reject(failure.code)
      return fail(failure instanceof WatermarkUnavailable ? 'watermark_unavailable' : 'processing_error')
    }
    // upsert : une reprise après un échec partiel réécrit simplement les mêmes chemins.
    for (const [path,bytes] of [[item.preview,variants.main],...(photographer ? [[item.thumb,variants.thumb]] : [])]) {
      if (!Buffer.isBuffer(bytes)) return fail('processing_error')
      const uploaded = await admin.storage.from('bcr-previews').upload(path,bytes,
        { contentType:'image/webp', upsert:true, cacheControl:'3600' })
      if (uploaded.error) return fail('storage_unavailable')
    }
    const ready = await admin.rpc('bcr_media_ready_v1',{ p_media:item.id, p_variant:photographer ? 'watermarked' : item.use })
    if (ready.error || ready.data?.ok !== true) {
      // Suppression simultanée possible : ne laisser aucune version orpheline dans bcr-previews.
      await admin.storage.from('bcr-previews').remove(photographer ? [item.preview,item.thumb] : [item.preview])
      return fail('storage_unavailable')
    }
    report('ready')
    return 'ready'
  }

  async function processBatch(limit = 5) {
    const { data, error: failure } = await admin.rpc('bcr_media_claim_v1',{ p_limit:limit })
    if (failure || data?.ok !== true || !Array.isArray(data.items)) throw new Error('File indisponible')
    const outcome = { claimed:data.items.length, ready:0, rejected:0, failed:0 }
    for (const item of data.items) {
      try { outcome[await processOne(item)]++ }
      catch {
        outcome.failed++
        log({ event:'bcr.media.process', ok:false, code:'processing_error' })
      }
    }
    return outcome
  }

  // Une seule passe à la fois dans ce processus. Les reprises passent par `node server.mjs process`.
  let running = null
  function schedule(deadline = Infinity) {
    if (running) return running
    running = (async () => {
      try { while (Date.now() < deadline && (await processBatch(3)).claimed > 0) { /* vider la file disponible */ } }
      catch { log({ event:'bcr.media.process', ok:false, code:'media_unavailable' }) }
      finally { running = null }
    })()
    return running
  }

  // Étape 7 : un invité peut voir (jamais télécharger) une photo de photographe publiée.
  // Plafond global par processus, en plus de la limitation par IP attendue à la passerelle.
  const guestLimit = Number(env.BCR_GUEST_URLS_PER_MINUTE ?? 600)
  let guestWindow = 0, guestCalls = 0
  function guestAllowed() {
    const minute = Math.floor(Date.now() / 60000)
    if (minute !== guestWindow) { guestWindow = minute; guestCalls = 0 }
    return Number.isInteger(guestLimit) && guestLimit > 0 && ++guestCalls <= guestLimit
  }

  async function execute(action, input, token) {
    const guest = token === null
    const user = createClient(url,key,guest ? options : { ...options, accessToken:async () => token })
    const rpc = action === 'bcr_media_url_v1' ? (guest ? 'bcr_media_public_v1' : 'bcr_media_access_v1')
      : action === 'bcr_video_url_v1' ? 'bcr_video_clip_access_v1'
      : action === 'bcr_highlight_url_v1' ? 'bcr_highlight_access_v1' : action
    if (guest && action === 'bcr_media_url_v1') input = { p_media:input.p_media, p_size:input.p_size ?? 'large' }
    const { data, error: failure, status } = await user.rpc(rpc,input)
    if (failure || typeof data?.ok !== 'boolean') {
      if (status === 401 || status === 403) return error('session_required')
      return error(status === 429 ? 'rate_limited' : 'media_unavailable')
    }
    if (!data.ok) return data
    // Le transfert TUS utilise le JWT du déposant. Aucune clé serveur dans ces paramètres.
    const tus = (reserved,mime) => {
      if (!uuid.test(reserved.media_id) || reserved.bucket !== 'bcr-originals' ||
          reserved.path !== reserved.media_id+'/source') return null
      const endpoint = new URL('/storage/v1/upload/resumable',url)
      endpoint.hostname = endpoint.hostname.replace(/^(\w+)\.supabase\.co$/, '$1.storage.supabase.co')
      return { ...reserved, tus:{
        endpoint:endpoint.href, chunkSize:6*1024*1024, removeFingerprintOnSuccess:true,
        metadata:{ bucketName:reserved.bucket, objectName:reserved.path, contentType:mime }
      } }
    }
    if (action === 'bcr_media_upload_v1') return tus(data,input.p_mime) ?? error('media_unavailable')
    if (action === 'bcr_photo_session_reserve_v1') {
      // Chaque élément garde son résultat (réservé, doublon, plafond). Une réponse incohérente annule tout.
      if (data.session_id !== input.p_session || !Array.isArray(data.items) ||
          data.items.length !== input.p_items.length) return error('media_unavailable')
      const items = []
      for (const [index,item] of data.items.entries()) {
        if (item?.index !== index || typeof item.ok !== 'boolean') return error('media_unavailable')
        if (!item.ok) { items.push(item); continue }
        const ready = tus(item,input.p_items[index].mime)
        if (!ready) return error('media_unavailable')
        items.push(ready)
      }
      return { ok:true, session_id:data.session_id, items }
    }
    if (action === 'bcr_media_url_v1') {
      const { path, ttl, download } = data
      const size = input.p_size ?? 'large'
      if (!Number.isSafeInteger(ttl) || ttl < 1 || ttl > 300 ||
          download !== (input.p_download ?? false) ||
          !(size === 'thumb' ? path === input.p_media+'/thumb' && !download :
            path === input.p_media+'/watermarked' || (!download && [input.p_media+'/avatar',input.p_media+'/cover'].includes(path))))
        return error('media_unavailable')
      const signed = await admin.storage.from('bcr-previews').createSignedUrl(path,ttl,{ download })
      if (signed.error || !signed.data?.signedUrl || new URL(signed.data.signedUrl).origin !== url)
        return error('media_unavailable')
      return { ok:true, url:signed.data.signedUrl, expires_in:ttl }
    }
    if (action === 'bcr_video_url_v1' || action === 'bcr_highlight_url_v1') {
      const part = input.p_part ?? 'clip'
      const { bucket, path, ttl } = data
      if (bucket !== 'bcr-clips' || path !== input.p_clip+(part === 'clip' ? '/clip.mp4' : '/poster.webp') ||
          !Number.isSafeInteger(ttl) || ttl < 1 || ttl > 300) return error('media_unavailable')
      const signed = await admin.storage.from('bcr-clips').createSignedUrl(path,ttl)
      if (signed.error || !signed.data?.signedUrl || new URL(signed.data.signedUrl).origin !== url)
        return error('media_unavailable')
      return { ok:true, url:signed.data.signedUrl, expires_in:ttl }
    }
    if (action === 'bcr_photo_download_v1' || action === 'bcr_photo_guest_download_v1') {
      // La base a vérifié l'achat payé (ou l'auteur) et la visibilité ; l'original n'est jamais signé ni servi tel quel.
      if (data.path !== input.p_media+'/source' || !['image/jpeg','image/png','image/webp'].includes(data.mime))
        return error('media_unavailable')
      const original = await admin.storage.from('bcr-originals').download(data.path)
      if (original.error || !original.data) return error('media_unavailable')
      const file = await clean(Buffer.from(await original.data.arrayBuffer()))
      return { ok:true, file, filename:'bcr-'+input.p_media.slice(0,8)+'.jpg' }
    }
    if (action === 'bcr_media_delete_v1') {
      if (input.p_confirm !== true || data.state !== 'deleting') return error('invalid_input')
      try {
        if ((await purge(input.p_media)).deleted === 1) return { ok:true, state:'deleted' }
      } catch {
        // Le statut deleting reste durable. Une reprise ne nécessite aucune nouvelle autorisation.
      }
      return error('cleanup_pending')
    }
    // Le traitement démarre après la réponse. Une erreur ici ne change pas la confirmation.
    if (action === 'bcr_media_confirm_v1' && data.state === 'uploaded' && processInline) schedule()
    return data
  }

  // Migration 48. Réveil du traitement : sans corps ni session, ne fait que vider la file déjà en base
  // (photos déposées par des comptes autorisés). Une passe à la fois, au plus une toutes les 5 s,
  // et la réponse attend la fin de la passe pour que Cloud Run garde le processeur alloué.
  const kickSpacing = 5000, kickBudget = 40000
  let lastKick = 0
  async function kick(request) {
    const reply = (body,status) => {
      log({ event:'bcr.media', action:'bcr_media_process_v1', ok:body.ok, code:body.code })
      return Response.json(body,{ status, headers:{ 'Cache-Control':'no-store' } })
    }
    if (request.method !== 'POST') return reply(error('invalid_input'),405)
    const now = Date.now()
    if (!running && now - lastKick < kickSpacing) return reply(error('rate_limited'),429)
    lastKick = now
    await schedule(now + kickBudget)
    return reply({ ok:true },200)
  }

  // CORS facultatif : BCR_MEDIA_ORIGINS liste les origines HTTPS des sites autorisés (vide par défaut).
  // L'app iPhone n'en a pas besoin ; un site web (studio BCR Photos) oui.
  const origins = new Set(String(env.BCR_MEDIA_ORIGINS ?? '').split(',').map(o => o.trim()).filter(o => {
    try { return new URL(o).protocol === 'https:' && new URL(o).origin === o } catch { return false }
  }))
  function cors(request) {
    const origin = request.headers.get('origin')
    if (!origin || !origins.has(origin)) return null
    return { 'Access-Control-Allow-Origin':origin, 'Vary':'Origin', 'Access-Control-Allow-Methods':'POST, OPTIONS',
      'Access-Control-Allow-Headers':'authorization, content-type', 'Access-Control-Expose-Headers':'content-disposition',
      'Access-Control-Max-Age':'600' }
  }
  async function handle(request) {
    const allow = cors(request)
    if (request.method === 'OPTIONS') return new Response(null,{ status:allow ? 204 : 403, headers:allow ?? {} })
    const response = await route(request)
    if (allow) for (const [k,v] of Object.entries(allow)) response.headers.set(k,v)
    return response
  }

  async function route(request) {
    const action = new URL(request.url).pathname.slice(1)
    if (action === 'bcr_media_process_v1') return kick(request)
    const send = (body,status) => {
      log({ event:'bcr.media', action:Object.hasOwn(fields,action) ? action : 'invalid', ok:body.ok, code:body.code })
      return Response.json(body,{ status, headers:{ 'Cache-Control':'private, no-store' } })
    }
    if (!Object.hasOwn(fields,action) || request.method !== 'POST' ||
        request.headers.get('content-type')?.split(';')[0].trim() !== 'application/json')
      return send(error('invalid_input'),400)
    const header = request.headers.get('authorization')
    const token = /^Bearer ([^\s]+)$/i.exec(header ?? '')?.[1] ?? null
    // Sans session : consultation d'une image publiée ou d'un moment fort, ou téléchargement d'un invité muni de sa clé (49).
    if (!token && (header || !['bcr_media_url_v1','bcr_highlight_url_v1','bcr_photo_guest_download_v1'].includes(action)))
      return send(error('session_required'),401)
    // Les fichiers passent directement par Storage. Limiter même les corps sans Content-Length.
    let raw = ''
    try {
      for await (const chunk of request.body) {
        if (raw.length + chunk.length > bodyLimit(action)) return send(error('invalid_input'),413)
        raw += Buffer.from(chunk).toString('utf8')
      }
    } catch { return send(error('invalid_input'),400) }
    let input
    try { input = JSON.parse(raw) } catch { return send(error('invalid_input'),400) }
    if (!valid(action,input)) return send(error('invalid_input'),400)
    if (!token) {
      if (input.p_download === true) return send(error('session_required'),401)
      if (!guestAllowed()) return send(error('rate_limited'),429)
    }
    try {
      const body = await execute(action,input,token)
      if (body.ok && body.file) {
        log({ event:'bcr.media', action, ok:true })
        return new Response(body.file,{ status:200, headers:{ 'Cache-Control':'private, no-store',
          'Content-Type':'image/jpeg', 'Content-Disposition':`attachment; filename="${body.filename}"`,
          'X-Content-Type-Options':'nosniff' } })
      }
      const status = { session_required:401, role_denied:403, storage_quota:409, confirm_deletion:409,
        cleanup_pending:202, rate_limited:429, media_unavailable:503, duplicate_photo:409,
        highlight_unavailable:404, session_unavailable:404,
        purchase_required:402 }
      return send(body,body.ok ? 200 : (status[body.code] ?? 400))
    } catch { return send(error('media_unavailable'),503) }
  }
  // Nettoyage : aucun routage HTTP. Traitement : seulement le réveil bcr_media_process_v1, sans paramètre.
  return { handle, cleanup: () => purge(null), process: processBatch, idle: () => running ?? Promise.resolve() }
}
