import { useState, type FormEvent } from 'react';
import { rpc, type EventItem, type MatchItem } from '../lib/api';
import { lightenVideo } from '../lib/lighten';
import { checkVideoFile, clipUrl, importClip, posterFromVideo, removeClip } from '../lib/media';
import { dateTime, day } from '../lib/format';
import { EventPicker, MatchPicker } from '../components/pickers';
import { Badge, Empty, Loading, Notice, Page, Pager, Tabs, errorText, useAction, useLoad } from '../components/ui';

export const KINDS: [string, string][] = [
  ['winner', 'Point gagnant'],
  ['rally', 'Échange long'],
  ['smash', 'Smash'],
  ['save', 'Sauvetage'],
  ['match_point', 'Balle de match'],
  ['other', 'Moment fort'],
];

type HState = 'candidate' | 'approved' | 'discarded' | 'suspended' | 'all';
export interface Highlight {
  clip_id: string;
  kind: { code: string; fr: string };
  title: { fr: string };
  caption: string | null;
  duration_ms: number | null;
  event: { id: string; title: string } | null;
  day: string | null;
  match: string | null;
  players: { id_bcr: string; name: string; side: string | null }[];
  state: 'candidate' | 'approved' | 'discarded';
  suspended: boolean;
  origin: string;
  confidence: number | null;
  created_at: string;
  clip_state: string;
  visible: boolean;
  waiting: 'clip' | 'consent' | null;
}

const LIMIT = 20;
const megabytes = (bytes: number) => `${(bytes / 1048576).toFixed(1).replace('.', ',')} Mo`;

export function Videos() {
  const [tab, setTab] = useState<HState>('approved');
  const [offset, setOffset] = useState(0);
  const [creating, setCreating] = useState(false);
  const list = useLoad(
    () => rpc<{ items: Highlight[] }>('bcr_admin_highlights_v1', { p_state: tab, p_limit: LIMIT, p_offset: offset }),
    [tab, offset],
  );
  return (
    <Page
      title="Courtes vidéos"
      intro="Moments forts affichés dans l'app (accueil, fiches, tournois). Extraits MP4 verticaux de 5 à 60 secondes, allégés automatiquement avant l'envoi."
      actions={<button className="primary" onClick={() => setCreating(true)}>Nouvelle vidéo</button>}
    >
      {creating && <NewClip onClose={() => setCreating(false)} onDone={() => { setCreating(false); setTab('approved'); void list.reload(); }} />}
      <Tabs
        value={tab}
        onChange={(v) => { setTab(v); setOffset(0); }}
        options={[['approved', 'Approuvées'], ['candidate', 'Proposées par l’IA'], ['suspended', 'Suspendues'], ['discarded', 'Écartées'], ['all', 'Toutes']]}
      />
      <Loading loading={list.loading} error={list.error} onRetry={list.reload} />
      {list.data && list.data.items.length === 0 && <Empty>Aucune vidéo ici.</Empty>}
      <div className="cards">
        {list.data?.items.map((h) => <ClipCard key={h.clip_id} h={h} onChange={list.reload} />)}
      </div>
      {list.data && <Pager offset={offset} limit={LIMIT} count={list.data.items.length} onChange={setOffset} />}
    </Page>
  );
}

function status(h: Highlight) {
  if (h.suspended) return <Badge tone="danger">Suspendue</Badge>;
  if (h.state === 'discarded') return <Badge>Écartée</Badge>;
  if (h.state === 'candidate') return <Badge tone="warn">À examiner{h.confidence != null ? ` · ${Math.round(h.confidence * 100)} %` : ''}</Badge>;
  if (h.visible) return <Badge tone="ok">En ligne</Badge>;
  if (h.waiting === 'clip') return <Badge tone="warn">Vidéo en préparation</Badge>;
  return <Badge tone="warn">Non publiée</Badge>;
}

function Preview({ clip }: { clip: string }) {
  const [src, setSrc] = useState<{ poster?: string; video?: string }>({});
  const [error, setError] = useState('');
  async function load(part: 'clip' | 'poster') {
    try {
      const url = await clipUrl(clip, part);
      setSrc((s) => (part === 'clip' ? { ...s, video: url } : { ...s, poster: url }));
    } catch (e) {
      setError(errorText(e));
    }
  }
  if (src.video) return <div className="poster"><video src={src.video} poster={src.poster} controls autoPlay playsInline /></div>;
  return (
    <button type="button" className="poster" onClick={() => load('clip')} title="Lire l'extrait">
      {src.poster ? <img src={src.poster} alt="" /> : error ? <span>{error}</span> : <span>▶ Lire</span>}
    </button>
  );
}

function ClipCard({ h, onChange }: { h: Highlight; onChange: () => void }) {
  const { busy, notice, run } = useAction();
  const [editing, setEditing] = useState(false);
  const [rights, setRights] = useState(false);
  const act = (key: string, fn: () => Promise<unknown>, ok: string) => run(key, fn, ok).then((done) => done && onChange());
  const review = (action: string) => act(action, () => rpc('bcr_admin_highlight_review_v1', { p_clip: h.clip_id, p_action: action, p_note: null }), 'Enregistré.');
  return (
    <article className="card clip">
      <Preview clip={h.clip_id} />
      <div className="stack">
        <div className="row">{status(h)} <Badge>{h.kind.fr}</Badge> <span className="muted small">{h.origin === 'system' ? 'IA' : 'Admin'} · {dateTime(h.created_at)}</span></div>
        <h3>{h.title.fr}</h3>
        {h.caption && <p>{h.caption}</p>}
        <p className="muted small">
          {h.event?.title ?? 'Tournoi inconnu'}{h.day ? ` · ${day(h.day)}` : ''} · {h.players.length ? h.players.map((p) => p.name).join(', ') : 'aucun joueur identifié'}
          {h.duration_ms ? ` · ${Math.round(h.duration_ms / 1000)} s` : ''}
        </p>
        {editing && <EditClip h={h} onDone={() => { setEditing(false); onChange(); }} />}
        {h.state === 'approved' && !h.suspended && !h.visible && h.waiting === 'consent' && (
          <div className="stack">
            <label className="check">
              <input type="checkbox" checked={rights} onChange={(e) => setRights(e.target.checked)} />
              J’atteste détenir les droits de diffusion de cette vidéo et l’accord des personnes qui y figurent (parent ou tuteur pour un mineur).
            </label>
            <div><button className="primary" disabled={!rights || busy !== null} onClick={() => act('publish', () => rpc('bcr_admin_highlight_publish_v1', { p_clip: h.clip_id, p_rights_confirmed: true }), 'Vidéo publiée dans l’app.')}>Publier</button></div>
          </div>
        )}
        <div className="row">
          {h.state === 'candidate' && <button disabled={busy !== null} onClick={() => review('approve')}>Approuver</button>}
          {h.state === 'candidate' && <button disabled={busy !== null} onClick={() => review('discard')}>Écarter</button>}
          {h.state !== 'candidate' && !h.suspended && h.state === 'approved' && <button disabled={busy !== null} onClick={() => review('suspend')}>Suspendre</button>}
          {h.suspended && <button disabled={busy !== null} onClick={() => review('restore')}>Rétablir</button>}
          {!editing && <button disabled={busy !== null} onClick={() => setEditing(true)}>Modifier</button>}
          <button className="danger" disabled={busy !== null} onClick={() => {
            if (window.confirm('Supprimer définitivement cette vidéo ? Le fichier est effacé.')) void act('delete', () => removeClip(h.clip_id), 'Vidéo supprimée.');
          }}>Supprimer</button>
        </div>
        <Notice notice={notice} />
      </div>
    </article>
  );
}

function EditClip({ h, onDone }: { h: Highlight; onDone: () => void }) {
  const [kind, setKind] = useState(h.kind.code);
  const [caption, setCaption] = useState(h.caption ?? '');
  const [match, setMatch] = useState<MatchItem | null>(null);
  const [changeMatch, setChangeMatch] = useState(false);
  const { busy, notice, run } = useAction();
  async function save(e: FormEvent) {
    e.preventDefault();
    const ok = await run('save', async () => {
      if (changeMatch) {
        // État complet : type, légende, rencontre, joueurs repris automatiquement du match validé.
        await rpc('bcr_admin_highlight_edit_v1', {
          p_clip: h.clip_id, p_kind: kind, p_caption: caption.trim() || null,
          p_day: match?.day ?? null, p_match: match?.match ?? null,
        });
      } else {
        await rpc('bcr_admin_highlight_update_v1', {
          p_clip: h.clip_id, p_kind: kind, p_caption: caption.trim() || null,
          p_previous_kind: h.kind.code, p_previous_caption: h.caption,
        });
      }
    }, 'Modifications enregistrées.');
    if (ok) onDone();
  }
  return (
    <form className="stack card" onSubmit={save}>
      <div className="grid2">
        <label>Type<select value={kind} onChange={(e) => setKind(e.target.value)}>{KINDS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
        <label>Légende (facultative, 280 caractères)<input maxLength={280} value={caption} onChange={(e) => setCaption(e.target.value)} /></label>
      </div>
      <label className="check"><input type="checkbox" checked={changeMatch} onChange={(e) => setChangeMatch(e.target.checked)} /> Changer le match (les joueurs sont repris du match validé)</label>
      {changeMatch && h.event && <MatchPicker event={h.event.id} value={match} onChange={setMatch} />}
      <Notice notice={notice} />
      <div className="row"><button className="primary" disabled={busy !== null}>Enregistrer</button><button type="button" onClick={onDone}>Annuler</button></div>
    </form>
  );
}

function NewClip({ onClose, onDone }: { onClose: () => void; onDone: () => void }) {
  const [event, setEvent] = useState<EventItem | null>(null);
  const [match, setMatch] = useState<MatchItem | null>(null);
  const [file, setFile] = useState<File | null>(null);
  const [kind, setKind] = useState('smash');
  const [caption, setCaption] = useState('');
  const [rights, setRights] = useState(false);
  const [step, setStep] = useState('');
  const { busy, notice, run } = useAction();
  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!event || !file) return;
    const ok = await run('create', async () => {
      const problem = checkVideoFile(file);
      if (problem) throw new Error(problem);
      setStep('Allègement de la vidéo…');
      const light = await lightenVideo(file, (p) => setStep(`Allègement de la vidéo… ${Math.round(p * 100)} %`));
      setStep('Préparation de l’affiche…');
      const { jpeg } = await posterFromVideo(light);
      setStep(`Envoi de la vidéo (${megabytes(file.size)} → ${megabytes(light.size)})…`);
      const clip = await importClip(event.id, light, jpeg);
      setStep('Enregistrement du moment…');
      await rpc('bcr_highlight_submit_v1', { p_clip: clip, p_kind: kind, p_caption: caption.trim() || null });
      if (match) {
        await rpc('bcr_admin_highlight_edit_v1', { p_clip: clip, p_kind: kind, p_caption: caption.trim() || null, p_day: match.day, p_match: match.match });
      }
      if (rights) {
        setStep('Publication…');
        await rpc('bcr_admin_highlight_publish_v1', { p_clip: clip, p_rights_confirmed: true });
      }
    }, rights ? 'Vidéo publiée.' : 'Vidéo enregistrée, pas encore publiée.');
    setStep('');
    if (ok) onDone();
  }
  return (
    <form className="card stack" onSubmit={submit}>
      <h2>Nouvelle vidéo</h2>
      <label>Tournoi</label>
      <EventPicker value={event} onChange={(v) => { setEvent(v); setMatch(null); }} />
      {event && <><label>Match (facultatif, pour nommer les joueurs)</label><MatchPicker event={event.id} value={match} onChange={setMatch} /></>}
      <label>Fichier vidéo (MP4 ou MOV, 5 à 60 s, allégé automatiquement)<input type="file" accept="video/mp4,video/quicktime" onChange={(e) => setFile(e.target.files?.[0] ?? null)} /></label>
      <div className="grid2">
        <label>Type<select value={kind} onChange={(e) => setKind(e.target.value)}>{KINDS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
        <label>Légende (facultative)<input maxLength={280} value={caption} onChange={(e) => setCaption(e.target.value)} /></label>
      </div>
      <label className="check">
        <input type="checkbox" checked={rights} onChange={(e) => setRights(e.target.checked)} />
        Publier tout de suite : j’atteste détenir les droits de diffusion et l’accord des personnes filmées (parent ou tuteur pour un mineur).
      </label>
      {step && <p className="muted">{step}</p>}
      <Notice notice={notice} />
      <div className="row">
        <button className="primary" disabled={!event || !file || busy !== null}>{rights ? 'Envoyer et publier' : 'Envoyer'}</button>
        <button type="button" onClick={onClose} disabled={busy !== null}>Annuler</button>
      </div>
    </form>
  );
}
