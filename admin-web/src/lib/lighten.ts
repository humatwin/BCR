import { BcrError } from './rpc';

// Allègement d'une vidéo dans le navigateur, avant l'envoi (WebCodecs, aucun serveur ni coût).
// Une capture d'écran d'iPhone pèse environ 10 Mbit/s : trop pour démarrer vite dans l'app.
export const LIGHT = { shortSide: 1080, bitrate: 3_000_000, frameRate: 30, keyFrame: 2 };
export const MAX_SOURCE = 500 * 1024 * 1024;
// Sans allègement possible, un original n'est accepté que s'il est déjà raisonnable.
export const MAX_UNTOUCHED = 12 * 1024 * 1024;

export interface SourceInfo {
  width: number;
  height: number;
  bitrate: number; // image et son, en bits par seconde
  codec: string | null;
}

/** Taille et débit visés, ou `null` si la vidéo est déjà légère (elle est alors recopiée sans perte). */
export function plan(source: SourceInfo): { width: number; height: number; bitrate: number } | null {
  const scale = Math.min(1, LIGHT.shortSide / Math.min(source.width, source.height));
  if (scale === 1 && source.codec === 'avc' && source.bitrate <= LIGHT.bitrate * 1.3) return null;
  const even = (n: number) => 2 * Math.round((n * scale) / 2);
  // Ne jamais viser plus que l'original : un fichier déjà compressé ne doit pas grossir.
  return { width: even(source.width), height: even(source.height), bitrate: Math.round(Math.min(LIGHT.bitrate, source.bitrate)) };
}

/** MP4 H.264 léger, avec l'index au début du fichier pour que la lecture démarre sans tout télécharger. */
export async function lightenVideo(file: File, onProgress?: (ratio: number) => void): Promise<File> {
  const m = await import('mediabunny');
  const input = new m.Input({ source: new m.BlobSource(file), formats: m.ALL_FORMATS });
  try {
    let duration: number;
    let info: SourceInfo;
    try {
      const track = await input.getPrimaryVideoTrack();
      if (!track) throw new Error('no_video');
      duration = await input.computeDuration();
      info = {
        width: await track.getDisplayWidth(),
        height: await track.getDisplayHeight(),
        bitrate: (file.size * 8) / duration,
        codec: await track.getCodec(),
      };
    } catch {
      throw new BcrError('invalid_video', 'Cette vidéo est illisible. Choisis un fichier MP4 ou MOV.');
    }
    if (duration < 5 || duration > 60) throw new BcrError('clip_length', 'L’extrait doit durer de 5 à 60 secondes.');

    try {
      const target = new m.BufferTarget();
      const output = new m.Output({ format: new m.Mp4OutputFormat({ fastStart: 'in-memory' }), target });
      const light = plan(info);
      const conversion = await m.Conversion.init({
        input,
        output,
        tracks: 'primary',
        video: light
          ? { width: light.width, height: light.height, fit: 'fill', codec: 'avc', frameRate: LIGHT.frameRate,
              quality: new m.Quality({ bitrate: light.bitrate }), keyFrameInterval: LIGHT.keyFrame, allowTransformationMetadata: false }
          : {},
        audio: { codec: 'aac' },
        // Les données personnelles de l'original (appareil, lieu) ne sont pas recopiées.
        tags: {},
        showWarnings: false,
      });
      // Une piste écartée (son illisible par exemple) donnerait une vidéo muette sans prévenir.
      if (!conversion.isValid || conversion.discardedTracks.length > 0) {
        throw new Error('unsupported: ' + conversion.discardedTracks.map((d) => `${d.track.type} ${d.reason}`).join(', '));
      }
      conversion.onProgress = onProgress;
      await conversion.execute();
      if (!target.buffer) throw new Error('empty');
      return new File([target.buffer], 'clip.mp4', { type: 'video/mp4' });
    } catch (e) {
      console.warn('lighten', e);
      if (file.size <= MAX_UNTOUCHED) return file;
      throw new BcrError('invalid_video', 'Ce navigateur ne peut pas alléger la vidéo. Réessaie avec Chrome ou Safari à jour.');
    }
  } finally {
    input.dispose();
  }
}
