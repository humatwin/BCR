// Fonction temporaire d'essai (staging) : dépôt d'un original fictif puis téléchargement acheté via Cloud Run.
// À neutraliser après l'essai. Ne contient aucun secret ; utilise les jetons des comptes fictifs fournis par l'appelant.
import jpeg from 'npm:jpeg-js@0.4.4'
const MEDIA = 'https://bcr-media-471983012835.northamerica-northeast1.run.app'
const base = Deno.env.get('SUPABASE_URL')!
const anon = Deno.env.get('SUPABASE_ANON_KEY')!
const uuid = /^[0-9a-f-]{36}$/

function image(): Uint8Array {
  const w = 1600, h = 1200, data = new Uint8Array(w * h * 4)
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const i = (y * w + x) * 4; data[i] = x * 255 / w; data[i + 1] = y * 255 / h; data[i + 2] = 128; data[i + 3] = 255 }
  const out = jpeg.encode({ data, width: w, height: h }, 70).data as Uint8Array
  // Segment EXIF minimal (TIFF little-endian, IFD vide) juste après SOI, pour vérifier qu'il est retiré.
  const tiff = [0x49, 0x49, 0x2a, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  const payload = [0x45, 0x78, 0x69, 0x66, 0, 0, ...tiff]
  const len = payload.length + 2
  const app1 = [0xff, 0xe1, len >> 8, len & 255, ...payload]
  return new Uint8Array([...out.slice(0, 2), ...app1, ...out.slice(2)])
}
function inspect(b: Uint8Array) {
  let exif = false, width = 0, height = 0
  for (let i = 2; i + 4 < b.length && b[i] === 0xff;) {
    const m = b[i + 1], len = (b[i + 2] << 8) | b[i + 3]
    if (m === 0xe1 && b[i + 4] === 0x45 && b[i + 5] === 0x78) exif = true
    if (m >= 0xc0 && m <= 0xc2) { height = (b[i + 5] << 8) | b[i + 6]; width = (b[i + 7] << 8) | b[i + 8] }
    if (m === 0xda) break
    i += 2 + len
  }
  return { soi: b[0] === 0xff && b[1] === 0xd8, exif, width, height, bytes: b.length }
}

Deno.serve(async req => {
  const { step, media, token } = await req.json()
  if (!uuid.test(media ?? '') || typeof token !== 'string') return Response.json({ ok: false }, { status: 400 })
  if (step === 'upload') {
    const body = image()
    const r = await fetch(`${base}/storage/v1/object/bcr-originals/${media}/source`, { method: 'POST',
      headers: { Authorization: 'Bearer ' + token, apikey: anon, 'Content-Type': 'image/jpeg' }, body })
    return Response.json({ status: r.status, sent: inspect(body), body: (await r.text()).slice(0, 200) })
  }
  if (step === 'download') {
    const r = await fetch(`${MEDIA}/bcr_photo_download_v1`, { method: 'POST',
      headers: { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_media: media }) })
    const type = r.headers.get('content-type') ?? ''
    const buf = new Uint8Array(await r.arrayBuffer())
    return Response.json({ status: r.status, type, disposition: r.headers.get('content-disposition'),
      got: type.startsWith('image/') ? inspect(buf) : new TextDecoder().decode(buf).slice(0, 300) })
  }
  return Response.json({ ok: false }, { status: 400 })
})
