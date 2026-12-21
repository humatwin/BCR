import sharp from 'sharp'
import { createHash } from 'node:crypto'
import { fileURLToPath } from 'node:url'

// Étape 7. Transformation d'un original privé en versions diffusables.
// sharp (libvips) décode réellement les pixels : un type MIME ou une extension ne suffit jamais.
// Aucune métadonnée n'est recopiée : EXIF (GPS, appareil, numéro de série), XMP, IPTC et profil
// ICC disparaissent. Les pixels sont redressés selon l'orientation EXIF puis convertis en sRGB.

// Mémoire bornée : pas de cache libvips, un seul fil de calcul par image.
sharp.cache(false)
sharp.concurrency(1)

export const LIMITS = Object.freeze({
  maxPixels: 50_000_000,   // au-delà, refus (protection contre les bombes de décompression)
  minSide: 100,            // côté minimal après redressement
  large: 2048,             // grande version filigranée, affichage et téléchargement
  thumb: 480,              // vignette filigranée des galeries
  avatar: 512,             // carré recadré, sans filigrane
  cover: 1600,             // couverture, sans filigrane
  maxOutput: 5 * 1024 * 1024 // plafond du conteneur bcr-previews
})

const formats = { jpeg:'image/jpeg', png:'image/png', webp:'image/webp' }

// Fichier refusé définitivement : l'original sera retiré et l'auteur verra la raison.
export class Rejection extends Error {
  constructor(code) { super(code); this.code = code }
}
// Le logo n'a pas pu être appliqué (fichier absent ou illisible). Jamais de diffusion sans logo.
export class WatermarkUnavailable extends Error {
  constructor() { super('watermark_unavailable'); this.code = 'watermark_unavailable' }
}

// Logo BCR blanc sur fond transparent, tiré de l'icône officielle (assets/bcr-watermark.png).
// Décision du propriétaire (2026-12-15) : seulement le logo, transparent et sans couleur.
const LOGO = fileURLToPath(new URL('./assets/bcr-watermark.png', import.meta.url))
const logoCache = new Map()

// Alpha du logo à la largeur voulue, octet par pixel, construit en JavaScript pour éviter
// toute ambiguïté de canaux dans libvips.
async function logoAlpha(width) {
  if (!logoCache.has(width)) {
    try {
      const { data, info } = await sharp(LOGO).ensureAlpha().resize({ width }).raw().toBuffer({ resolveWithObject: true })
      if (!info.width || !info.height || info.channels !== 4) throw new Error('logo illisible')
      const alpha = Buffer.alloc(info.width * info.height)
      for (let i = 0; i < alpha.length; i++) alpha[i] = data[i * 4 + 3]
      logoCache.set(width, { alpha, width: info.width, height: info.height })
    } catch { throw new WatermarkUnavailable() }
  }
  return logoCache.get(width)
}

// Calque RGBA d'une seule couleur, alpha = alpha du logo × opacité, décalé de pad pixels.
function tint(base, [red, green, blue], opacity, pad) {
  const width = base.width + 2 * pad, height = base.height + 2 * pad
  const data = Buffer.alloc(width * height * 4)
  for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
    const o = (y * width + x) * 4
    data[o] = red; data[o + 1] = green; data[o + 2] = blue
    const sx = x - pad, sy = y - pad
    if (sx >= 0 && sy >= 0 && sx < base.width && sy < base.height) data[o + 3] = Math.round(base.alpha[sy * base.width + sx] * opacity)
  }
  return { data, width, height }
}

// Styles du logo. Photos : rouge, plus grand et plus opaque (décision du propriétaire, 2026-12-21 : « mets le filigrane
// en rouge pour qu'il paraisse plus »). Vidéos (étape 12) : blanc à 45 %, inchangé.
export const MARKS = Object.freeze({
  photo: Object.freeze({ color: [225, 20, 30], opacity: 0.8, scale: 0.18 }),
  video: Object.freeze({ color: [255, 255, 255], opacity: 0.45, scale: 0.14 })
})

// Logo en bas à droite, avec une ombre noire diffuse à 25 % pour rester lisible sur tous les fonds.
async function renderMark(imageWidth, imageHeight, style = MARKS.photo) {
  const margin = Math.max(6, Math.round(Math.min(imageWidth, imageHeight) * 0.025))
  const size = Math.max(40, Math.round(Math.min(imageWidth, imageHeight * 1.5) * style.scale))
  const base = await logoAlpha(size)
  if (base.width > imageWidth - 2 * margin || base.height > imageHeight - 2 * margin) throw new WatermarkUnavailable()
  const blur = Math.max(1, Math.round(size / 60)), pad = blur * 2
  const logo = tint(base, style.color, style.opacity, 0)
  const soft = tint(base, [0, 0, 0], 0.25, pad)
  const shadow = await sharp(soft.data, { raw: { width: soft.width, height: soft.height, channels: 4 } })
    .blur(blur).raw().toBuffer()
  const left = imageWidth - base.width - margin, top = imageHeight - base.height - margin
  const raw = (layer) => ({ width: layer.width, height: layer.height, channels: 4 })
  // L'ombre peut déborder du cadre : on la rogne pour rester dans l'image.
  const ox0 = left - pad + 1, oy0 = top - pad + 1
  const sx = Math.max(0, ox0), sy = Math.max(0, oy0)
  const cut = { left: sx - ox0, top: sy - oy0 }
  cut.width = Math.min(soft.width - cut.left, imageWidth - sx)
  cut.height = Math.min(soft.height - cut.top, imageHeight - sy)
  const shadowLayer = await sharp(shadow, { raw: raw(soft) }).extract(cut)
    .png().toBuffer()
  return [
    { input: shadowLayer, left: sx, top: sy },
    { input: logo.data, raw: raw(logo), left, top }
  ]
}

// Étape 12. Calque transparent de la taille d'une image vidéo, logo déjà placé en bas à droite :
// logo blanc à 45 % (MARKS.video), comme avant le passage des photos au rouge. ffmpeg le superpose à chaque image de l'extrait.
export async function markLayer(width, height) {
  const marks = await renderMark(width, height, MARKS.video)
  return sharp({ create:{ width, height, channels:4, background:{ r:0, g:0, b:0, alpha:0 } } })
    .composite(marks).png().toBuffer()
}

// WebP sous le plafond du conteneur, en baissant la qualité si nécessaire.
async function encode(pipeline, quality) {
  for (let q = quality; q >= 40; q -= 10) {
    const output = await pipeline.clone().webp({ quality: q, effort: 4 }).toBuffer()
    if (output.length <= LIMITS.maxOutput) return output
  }
  throw new Rejection('too_large')
}

async function watermarked(bytes, side, quality) {
  const input = { limitInputPixels: LIMITS.maxPixels, failOn: 'error' }
  const { data, info } = await sharp(bytes, input).rotate()
    .resize({ width: side, height: side, fit: 'inside', withoutEnlargement: true })
    .toColourspace('srgb').raw().toBuffer({ resolveWithObject: true })
  const marks = await renderMark(info.width, info.height)
  const pipeline = sharp(data, { raw: { width: info.width, height: info.height, channels: info.channels } })
    .composite(marks)
  return encode(pipeline, quality)
}

/**
 * Valide un original et produit ses versions WebP.
 * @param {Buffer} bytes octets de l'original
 * @param {{use:string, mime:string, sha256?:string|null}} job
 * @returns {Promise<{main:Buffer, thumb?:Buffer}>} main = avatar, couverture ou grande version filigranée
 * @throws {Rejection|WatermarkUnavailable}
 */
export async function renderVariants(bytes, { use, mime, sha256 = null }) {
  // 1. L'empreinte annoncée au dépôt doit correspondre aux octets reçus (doublons de l'étape 6).
  if (sha256 && createHash('sha256').update(bytes).digest('hex') !== sha256) throw new Rejection('hash_mismatch')

  // 2. En-tête seulement : refuser un format inattendu ou une image géante avant de décoder.
  let meta
  try { meta = await sharp(bytes, { limitInputPixels: false }).metadata() }
  catch { throw new Rejection('not_an_image') }
  if (!meta.width || !meta.height) throw new Rejection('not_an_image')
  if (formats[meta.format] !== mime) throw new Rejection('format_mismatch')
  if ((meta.pages ?? 1) > 1) throw new Rejection('animated')
  if (meta.width * meta.height > LIMITS.maxPixels) throw new Rejection('too_large')
  if (Math.min(meta.width, meta.height) < LIMITS.minSide) throw new Rejection('too_small')

  // 3. Décodage complet : un fichier tronqué ou corrompu est refusé.
  try { await sharp(bytes, { limitInputPixels: LIMITS.maxPixels, failOn: 'error' }).stats() }
  catch { throw new Rejection('not_an_image') }

  const input = { limitInputPixels: LIMITS.maxPixels, failOn: 'error' }
  if (use === 'avatar') {
    return { main: await encode(sharp(bytes, input).rotate()
      .resize({ width: LIMITS.avatar, height: LIMITS.avatar, fit: 'cover', position: 'attention' })
      .toColourspace('srgb'), 82) }
  }
  if (use === 'cover') {
    return { main: await encode(sharp(bytes, input).rotate()
      .resize({ width: LIMITS.cover, height: LIMITS.cover, fit: 'inside', withoutEnlargement: true })
      .toColourspace('srgb'), 82) }
  }
  if (!['portfolio','player'].includes(use)) throw new Error('Usage inattendu')
  return {
    main: await watermarked(bytes, LIMITS.large, 82),
    thumb: await watermarked(bytes, LIMITS.thumb, 75)
  }
}

/**
 * Migration 47 : version achetée, sans logo. Pleine définition, redressée, sRGB, JPEG qualité 92.
 * sharp ne recopie aucune métadonnée (EXIF, GPS, XMP, IPTC) sans withMetadata().
 * @param {Buffer} bytes octets de l'original déjà validé par le traitement de l'étape 7
 * @returns {Promise<Buffer>}
 */
export async function renderClean(bytes) {
  return sharp(bytes, { limitInputPixels: LIMITS.maxPixels, failOn: 'error' }).rotate()
    .toColourspace('srgb').jpeg({ quality: 92, chromaSubsampling: '4:4:4' }).toBuffer()
}
