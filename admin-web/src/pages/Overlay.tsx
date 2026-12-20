import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { Board, type LiveData } from '../components/Board';

// Page publique à ajouter dans OBS comme « Source navigateur » (fond transparent, 1920×1080).
// Lit bcr_live_v1 toutes les 1,5 s ; en cas d'erreur réseau, garde le dernier état affiché.
export const POLL_MS = 1500;

export function Overlay() {
  const [live, setLive] = useState<LiveData | null>(null);
  useEffect(() => {
    document.documentElement.classList.add('overlay-page');
    let stop = false;
    let timer: ReturnType<typeof setTimeout>;
    const tick = async () => {
      const { data, error } = await supabase.rpc('bcr_live_v1');
      if (!stop && !error && data && (data as { ok?: boolean }).ok) setLive((data as { live: LiveData | null }).live);
      if (!stop) timer = setTimeout(tick, POLL_MS);
    };
    void tick();
    return () => {
      stop = true;
      clearTimeout(timer);
    };
  }, []);
  if (!live || live.status === 'ended') return null;
  // Filigrane BCR en bas à droite, présent tant qu'un live est ouvert, même si le tableau est masqué.
  return (
    <>
      {live.board && (
        <div className="overlay-wrap">
          <Board live={live} />
        </div>
      )}
      <img className="overlay-mark" src="/bcr-watermark.png" alt="BCR" />
    </>
  );
}
