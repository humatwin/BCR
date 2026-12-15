import sharp from 'sharp'
import { createHash } from 'node:crypto'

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
// Le badge n'a pas pu être dessiné (police absente par exemple). Jamais de diffusion sans badge.
export class WatermarkUnavailable extends Error {
  constructor() { super('watermark_unavailable'); this.code = 'watermark_unavailable' }
}

// Le nom de crédit est validé en SQL. On échappe quand même le balisage Pango.
function escapeMarkup(text) {
  return text.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/'/g,'&#39;').replace(/"/g,'&quot;')
}

// Badge « © Nom · BCR » : texte blanc sur fond noir à 45 %, coins arrondis.
async function renderBadge(credit, imageWidth, imageHeight, fontfile) {
  const margin = Math.max(6, Math.round(Math.min(imageWidth, imageHeight) * 0.02))
  let size = Math.max(11, Math.round(imageWidth * 0.022))
  for (;;) {
    let text
    try {
      text = await sharp({ text: {
        text: `<span foreground="white">${escapeMarkup('© ' + credit + ' · BCR')}</span>`,
        font: `sans-serif bold ${size}`, dpi: 72, rgba: true, ...(fontfile ? { fontfile } : {})
      } }).png().toBuffer({ resolveWithObject: true })
    } catch { throw new WatermarkUnavailable() }
    // Un texte vide signifie qu'aucune police n'a été trouvée : refuser plutôt que diffuser sans badge.
    const alpha = (await sharp(text.data).stats()).channels[3]
    if (!alpha || alpha.max === 0) throw new WatermarkUnavailable()
    const pad = Math.max(4, Math.round(size * 0.45))
    const width = text.info.width + 2 * pad, height = text.info.height + 2 * pad
    if (width > imageWidth - 2 * margin || height > imageHeight - 2 * margin) {
      if (size <= 8) throw new WatermarkUnavailable()
      size = Math.max(8, Math.floor(size * 0.8))
      continue
    }
    const radius = Math.round(height / 4)
    const background = Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}">` +
      `<rect width="${width}" height="${height}" rx="${radius}" ry="${radius}" fill="black" fill-opacity="0.45"/></svg>`)
    const input = await sharp(background).composite([{ input: text.data, left: pad, top: pad }]).png().toBuffer()
    return { input, left: imageWidth - width - margin, top: imageHeight - height - margin }
  }
}

// WebP sous le plafond du conteneur, en baissant la qualité si nécessaire.
async function encode(pipeline, quality) {
  for (let q = quality; q >= 40; q -= 10) {
    const output = await pipeline.clone().webp({ quality: q, effort: 4 }).toBuffer()
    if (output.length <= LIMITS.maxOutput) return output
  }
  throw new Rejection('too_large')
}

async function watermarked(bytes, side, credit, fontfile, quality) {
  const input = { limitInputPixels: LIMITS.maxPixels, failOn: 'error' }
  const { data, info } = await sharp(bytes, input).rotate()
    .resize({ width: side, height: side, fit: 'inside', withoutEnlargement: true })
    .toColourspace('srgb').raw().toBuffer({ resolveWithObject: true })
  const badge = await renderBadge(credit, info.width, info.height, fontfile)
  const pipeline = sharp(data, { raw: { width: info.width, height: info.height, channels: info.channels } })
    .composite([badge])
  return encode(pipeline, quality)
}

/**
 * Valide un original et produit ses versions WebP.
 * @param {Buffer} bytes octets de l'original
 * @param {{use:string, mime:string, sha256?:string|null, credit?:string|null, fontfile?:string}} job
 * @returns {Promise<{main:Buffer, thumb?:Buffer}>} main = avatar, couverture ou grande version filigranée
 * @throws {Rejection|WatermarkUnavailable}
 */
export async function renderVariants(bytes, { use, mime, sha256 = null, credit = null, fontfile }) {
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
  if (typeof credit !== 'string' || credit.length < 2) throw new WatermarkUnavailable()
  return {
    main: await watermarked(bytes, LIMITS.large, credit, fontfile, 82),
    thumb: await watermarked(bytes, LIMITS.thumb, credit, fontfile, 75)
  }
}
