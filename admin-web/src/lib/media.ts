import { supabase, config } from './supabase';
import { MAX_SOURCE } from './lighten';
import { BcrError, messageFor } from './rpc';

// Limite du service pour le fichier envoyé. L'original peut être plus lourd : il est allégé avant (lighten.ts).
const MAX_VIDEO = 32 * 1024 * 1024;
const UUID = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;

async function token(): Promise<string> {
  const { data } = await supabase.auth.getSession();
  const t = data.session?.access_token;
  if (!t) throw new BcrError('session_required', messageFor('session_required'));
  return t;
}

async function edge(route: string, body: BodyInit, headers: Record<string, string>): Promise<Record<string, unknown>> {
  let res: Response;
  try {
    res = await fetch(`${config.url}/functions/v1/bcr-media/${route}`, {
      method: 'POST',
      headers: { apikey: config.key, Authorization: `Bearer ${await token()}`, ...headers },
      body,
    });
  } catch {
    throw new BcrError('network', messageFor('network'));
  }
  const data = (await res.json().catch(() => null)) as Record<string, unknown> | null;
  if (!data || data.ok !== true) {
    const code = String(data?.code ?? 'media_unavailable');
    const msg = (data?.message as { fr?: string } | undefined)?.fr;
    throw new BcrError(code, messageFor(code, msg));
  }
  return data;
}

// Corps attendu par bcr_admin_video_import_v1 : l'affiche JPEG suivie du MP4, avec la taille de l'affiche en en-tête.
export function importBody(poster: Uint8Array, mp4: Uint8Array): Uint8Array {
  const out = new Uint8Array(poster.length + mp4.length);
  out.set(poster, 0);
  out.set(mp4, poster.length);
  return out;
}

export function checkVideoFile(file: File): string | null {
  if (file.type && file.type !== 'video/mp4' && file.type !== 'video/quicktime') return 'Le fichier doit être une vidéo MP4 ou MOV.';
  if (file.size > MAX_SOURCE) return 'La vidéo dépasse 500 Mo.';
  if (file.size < 1024) return 'Fichier vide ou trop petit.';
  return null;
}

export async function importClip(event: string, file: File, poster: Uint8Array): Promise<string> {
  if (!UUID.test(event)) throw new BcrError('invalid_input', 'Choisis un tournoi.');
  const problem = checkVideoFile(file);
  if (problem) throw new BcrError('invalid_input', problem);
  if (file.size > MAX_VIDEO) throw new BcrError('invalid_input', 'La vidéo dépasse encore 32 Mo après allègement.');
  const mp4 = new Uint8Array(await file.arrayBuffer());
  const body = importBody(poster, mp4);
  const r = await edge('bcr_admin_video_import_v1', body as unknown as BodyInit, {
    'Content-Type': 'application/octet-stream',
    'x-bcr-event': event,
    'x-bcr-poster': String(poster.length),
  });
  const clip = String(r.clip_id ?? '');
  if (!UUID.test(clip)) throw new BcrError('media_unavailable', messageFor('media_unavailable'));
  return clip;
}

// Lien signé de 60 s vers l'extrait ou son affiche (aperçu administrateur, même avant publication).
export async function clipUrl(clip: string, part: 'clip' | 'poster'): Promise<string> {
  const r = await edge('bcr_video_url_v1', JSON.stringify({ p_clip: clip, p_part: part }), { 'Content-Type': 'application/json' });
  const url = String(r.url ?? '');
  if (!url.startsWith(config.url + '/storage/v1/')) throw new BcrError('media_unavailable', messageFor('media_unavailable'));
  return url;
}

export async function removeClip(clip: string): Promise<void> {
  await edge('bcr_admin_video_remove_v1', JSON.stringify({ p_clip: clip, p_confirm: true }), { 'Content-Type': 'application/json' });
}

// Affiche JPEG de 640 px au plus, tirée d'une image de la vidéo (1 s, ou le milieu si plus court).
export function posterFromVideo(file: File): Promise<{ jpeg: Uint8Array; durationMs: number }> {
  return new Promise((resolve, reject) => {
    const url = URL.createObjectURL(file);
    const video = document.createElement('video');
    video.muted = true;
    video.playsInline = true;
    video.preload = 'auto';
    const fail = () => {
      URL.revokeObjectURL(url);
      reject(new BcrError('invalid_video', messageFor('invalid_video')));
    };
    video.onerror = fail;
    video.onloadedmetadata = () => {
      const d = video.duration;
      if (!Number.isFinite(d) || d <= 0) return fail();
      video.currentTime = Math.min(1, d / 2);
    };
    video.onseeked = () => {
      const scale = Math.min(1, 640 / Math.max(video.videoWidth, video.videoHeight));
      const canvas = document.createElement('canvas');
      canvas.width = Math.max(1, Math.round(video.videoWidth * scale));
      canvas.height = Math.max(1, Math.round(video.videoHeight * scale));
      canvas.getContext('2d')!.drawImage(video, 0, 0, canvas.width, canvas.height);
      canvas.toBlob(
        async (blob) => {
          URL.revokeObjectURL(url);
          if (!blob) return reject(new BcrError('invalid_video', messageFor('invalid_video')));
          const jpeg = new Uint8Array(await blob.arrayBuffer());
          if (jpeg.length > 300000) return reject(new BcrError('invalid_video', 'Affiche trop lourde.'));
          resolve({ jpeg, durationMs: Math.round(video.duration * 1000) });
        },
        'image/jpeg',
        0.8,
      );
    };
    video.src = url;
  });
}
