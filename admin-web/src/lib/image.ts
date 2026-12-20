// Réduit une image en JPEG (côté navigateur) et la renvoie en base64, sous la limite donnée.
export async function jpegBase64(file: File, maxSide = 1280, maxBytes = 300_000): Promise<string> {
  const bitmap = await createImageBitmap(file);
  for (const [side, quality] of [[maxSide, 0.82], [maxSide, 0.7], [960, 0.7], [720, 0.65]] as const) {
    const scale = Math.min(1, side / Math.max(bitmap.width, bitmap.height));
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(bitmap.width * scale);
    canvas.height = Math.round(bitmap.height * scale);
    canvas.getContext('2d')!.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    const blob = await new Promise<Blob | null>((r) => canvas.toBlob(r, 'image/jpeg', quality));
    if (blob && blob.size <= maxBytes) return bytesToBase64(new Uint8Array(await blob.arrayBuffer()));
  }
  throw new Error('Image trop lourde, même réduite (300 Ko au plus).');
}

export function bytesToBase64(bytes: Uint8Array): string {
  let s = '';
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
}
