import { createClient } from '@supabase/supabase-js'
import { pipeline } from 'node:stream/promises'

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
  bcr_media_url_v1: ['p_media','p_download'],
  bcr_media_delete_v1: ['p_media','p_confirm']
}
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
    ['p_download','p_confirm'].every(k => !(k in input) || typeof input[k] === 'boolean')
}

// À instancier exclusivement sur le serveur. Les RPC de décision reçoivent le JWT utilisateur.
// Seul le serveur peut signer un aperçu ou terminer une suppression déjà autorisée.
export function createMediaService({ env = process.env, transport = fetch, log = () => {} } = {}) {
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
            ![task.id+'/avatar',task.id+'/cover',task.id+'/watermarked'].includes(task.preview)) throw new Error('Cible inattendue')
        // L'API peut être rejouée après un retrait partiel. Ne jamais effacer par SQL.
        for (const [bucket,path] of [['bcr-previews',task.preview],['bcr-originals',task.original]]) {
          const result = await admin.storage.from(bucket).remove([path])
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

  async function execute(action, input, token) {
    const user = createClient(url,key,{ ...options, accessToken:async () => token })
    const rpc = action === 'bcr_media_url_v1' ? 'bcr_media_access_v1' : action
    const { data, error: failure, status } = await user.rpc(rpc,input)
    if (failure || typeof data?.ok !== 'boolean') {
      if (status === 401 || status === 403) return error('session_required')
      return error(status === 429 ? 'rate_limited' : 'media_unavailable')
    }
    if (!data.ok) return data
    if (action === 'bcr_media_upload_v1') {
      // Le transfert TUS utilise le JWT du déposant. Aucune clé serveur dans ces paramètres.
      if (!uuid.test(data.media_id) || data.bucket !== 'bcr-originals' ||
          data.path !== data.media_id+'/source') return error('media_unavailable')
      const endpoint = new URL('/storage/v1/upload/resumable',url)
      endpoint.hostname = endpoint.hostname.replace(/^(\w+)\.supabase\.co$/, '$1.storage.supabase.co')
      return { ...data, tus:{
        endpoint:endpoint.href, chunkSize:6*1024*1024, removeFingerprintOnSuccess:true,
        metadata:{ bucketName:data.bucket, objectName:data.path, contentType:input.p_mime }
      } }
    }
    if (action === 'bcr_media_url_v1') {
      const { path, ttl, download } = data
      if (!Number.isSafeInteger(ttl) || ttl < 1 || ttl > 300 ||
          download !== (input.p_download ?? false) ||
          !(path === input.p_media+'/watermarked' || (!download && [input.p_media+'/avatar',input.p_media+'/cover'].includes(path))))
        return error('media_unavailable')
      const signed = await admin.storage.from('bcr-previews').createSignedUrl(path,ttl,{ download })
      if (signed.error || !signed.data?.signedUrl || new URL(signed.data.signedUrl).origin !== url)
        return error('media_unavailable')
      return { ok:true, url:signed.data.signedUrl, expires_in:ttl }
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
    return data
  }

  async function handle(request) {
    const action = new URL(request.url).pathname.slice(1)
    const send = (body,status) => {
      log({ event:'bcr.media', action:Object.hasOwn(fields,action) ? action : 'invalid', ok:body.ok, code:body.code })
      return Response.json(body,{ status, headers:{ 'Cache-Control':'private, no-store' } })
    }
    if (!Object.hasOwn(fields,action) || request.method !== 'POST' ||
        request.headers.get('content-type')?.split(';')[0].trim() !== 'application/json')
      return send(error('invalid_input'),400)
    const token = /^Bearer ([^\s]+)$/i.exec(request.headers.get('authorization') ?? '')?.[1]
    if (!token) return send(error('session_required'),401)
    // Les fichiers passent directement par Storage. Limiter même les corps sans Content-Length.
    let raw = ''
    try {
      for await (const chunk of request.body) {
        if (raw.length + chunk.length > 2048) return send(error('invalid_input'),413)
        raw += Buffer.from(chunk).toString('utf8')
      }
    } catch { return send(error('invalid_input'),400) }
    let input
    try { input = JSON.parse(raw) } catch { return send(error('invalid_input'),400) }
    if (!valid(action,input)) return send(error('invalid_input'),400)
    try {
      const body = await execute(action,input,token)
      const status = { session_required:401, role_denied:403, storage_quota:409, confirm_deletion:409,
        cleanup_pending:202, rate_limited:429, media_unavailable:503, duplicate_photo:409 }
      return send(body,body.ok ? 200 : (status[body.code] ?? 400))
    } catch { return send(error('media_unavailable'),503) }
  }
  // Aucun routage HTTP vers cette opération de maintenance privée.
  return { handle, cleanup: () => purge(null) }
}
