import { useEffect, useState, type FormEvent } from 'react';
import { rpc, type EventItem } from '../lib/api';
import { dateTime, isoToLocalInput, localInputToIso } from '../lib/format';
import { jpegBase64 } from '../lib/image';
import { EventPicker } from '../components/pickers';
import { Badge, Empty, Loading, Notice, Page, Pager, Tabs, useAction, useLoad } from '../components/ui';

export interface Announcement {
  id: string;
  state: 'draft' | 'published' | 'archived';
  live: boolean;
  revision: number;
  title_fr: string; body_fr: string | null; label_fr: string | null;
  title_en: string | null; body_en: string | null; label_en: string | null;
  link_kind: 'url' | 'player' | 'event' | null; link_target: string | null;
  pin: number | null;
  starts_at: string | null; ends_at: string | null;
  photo_id: string | null;
  updated_at: string; published_at: string | null;
}
type Filter = 'live' | 'draft' | 'published' | 'archived' | '';
const LIMIT = 25;

export function Announcements() {
  const [filter, setFilter] = useState<Filter>('');
  const [offset, setOffset] = useState(0);
  const [editing, setEditing] = useState<Announcement | 'new' | null>(null);
  const list = useLoad(
    () => rpc<{ items: Announcement[]; total: number; home_limit: number }>('bcr_admin_announcements_v1', { p_state: filter || null, p_limit: LIMIT, p_offset: offset }),
    [filter, offset],
  );
  return (
    <Page
      title="Annonces"
      intro="Le carrousel « à la une » de l'accueil de l'app montre 10 annonces en ligne au plus : épinglées d'abord, puis les plus récentes."
      actions={<button className="primary" onClick={() => setEditing('new')}>Nouvelle annonce</button>}
    >
      {editing && <AnnouncementForm a={editing === 'new' ? null : editing} onClose={() => setEditing(null)} onSaved={() => { setEditing(null); void list.reload(); }} />}
      <Tabs value={filter} onChange={(v) => { setFilter(v); setOffset(0); }} options={[['', 'Toutes'], ['live', 'En ligne'], ['draft', 'Brouillons'], ['published', 'Publiées'], ['archived', 'Archivées']]} />
      <Loading loading={list.loading} error={list.error} onRetry={list.reload} />
      {list.data && list.data.items.length === 0 && <Empty>Aucune annonce.</Empty>}
      <div className="cards">
        {list.data?.items.map((a) => <AnnouncementCard key={a.id} a={a} onEdit={() => setEditing(a)} onChange={list.reload} />)}
      </div>
      {list.data && <Pager offset={offset} limit={LIMIT} count={list.data.items.length} onChange={setOffset} />}
    </Page>
  );
}

function stateBadge(a: Announcement) {
  if (a.live) return <Badge tone="ok">En ligne</Badge>;
  if (a.state === 'published') return <Badge tone="warn">Publiée, hors période</Badge>;
  if (a.state === 'draft') return <Badge>Brouillon</Badge>;
  return <Badge>Archivée</Badge>;
}

function Photo({ id }: { id: string }) {
  const [src, setSrc] = useState('');
  useEffect(() => {
    let live = true;
    rpc<{ jpeg: string }>('bcr_announcement_photo_v1', { p_photo: id })
      .then((r) => live && setSrc(`data:image/jpeg;base64,${r.jpeg}`))
      .catch(() => undefined);
    return () => { live = false; };
  }, [id]);
  return src ? <img className="announce-photo" src={src} alt="" /> : null;
}

function AnnouncementCard({ a, onEdit, onChange }: { a: Announcement; onEdit: () => void; onChange: () => void }) {
  const { busy, notice, run } = useAction();
  const [log, setLog] = useState<{ action: string; revision: number; at?: string; created_at?: string }[] | null>(null);
  const state = (action: string, ok: string) =>
    run(action, () => rpc('bcr_admin_announcement_state_v1', { p_id: a.id, p_revision: a.revision, p_action: action }), ok).then((d) => d && onChange());
  return (
    <article className="card stack">
      <div className="row">{stateBadge(a)} {a.label_fr && <Badge tone="danger">{a.label_fr}</Badge>} {a.pin && <Badge>Épinglée #{a.pin}</Badge>}
        <span className="muted small">Du {dateTime(a.starts_at)}{a.ends_at ? ` au ${dateTime(a.ends_at)}` : ''}</span></div>
      <h3>{a.title_fr}</h3>
      {a.body_fr && <p style={{ whiteSpace: 'pre-line' }}>{a.body_fr}</p>}
      {a.photo_id && <Photo id={a.photo_id} />}
      {a.title_en && <p className="muted small">EN : {a.title_en}</p>}
      {a.link_kind && <p className="muted small">Lien : {a.link_kind === 'url' ? a.link_target : `${a.link_kind === 'player' ? 'fiche' : 'tournoi'} ${a.link_target}`}</p>}
      <div className="row">
        <button onClick={onEdit} disabled={busy !== null}>Modifier</button>
        {a.state !== 'published' && <button className="primary" disabled={busy !== null} onClick={() => state('publish', 'Annonce publiée.')}>Publier</button>}
        {a.state === 'published' && <button disabled={busy !== null} onClick={() => state('unpublish', 'Annonce retirée (brouillon).')}>Dépublier</button>}
        {a.state !== 'archived' && <button disabled={busy !== null} onClick={() => state('archive', 'Annonce archivée.')}>Archiver</button>}
        {a.state === 'draft' && !a.published_at && <button className="danger" disabled={busy !== null} onClick={() => window.confirm('Supprimer ce brouillon ?') && state('delete', 'Brouillon supprimé.')}>Supprimer</button>}
        <button className="link" onClick={async () => setLog(log ? null : (await rpc<{ items: never[] }>('bcr_admin_announcement_log_v1', { p_id: a.id })).items)}>Historique</button>
      </div>
      {log && <ul className="small muted">{log.map((l, i) => <li key={i}>{l.action} · révision {l.revision} · {dateTime(l.at ?? l.created_at)}</li>)}</ul>}
      <Notice notice={notice} />
    </article>
  );
}

const FIELDS = ['title_fr', 'body_fr', 'label_fr', 'title_en', 'body_en', 'label_en'] as const;

export function diffFields(before: Partial<Announcement> | null, after: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(after)) {
    const prev = before ? (before as Record<string, unknown>)[k] ?? null : null;
    if (before === null ? v !== null : v !== prev) out[k] = v;
  }
  return out;
}

function AnnouncementForm({ a, onClose, onSaved }: { a: Announcement | null; onClose: () => void; onSaved: () => void }) {
  const [v, setV] = useState<Record<string, string>>(() => Object.fromEntries(FIELDS.map((f) => [f, (a?.[f] as string) ?? ''])));
  const [linkKind, setLinkKind] = useState<string>(a?.link_kind ?? '');
  const [url, setUrl] = useState(a?.link_kind === 'url' ? a.link_target ?? '' : '');
  const [player, setPlayer] = useState(a?.link_kind === 'player' ? a.link_target ?? '' : '');
  const [event, setEvent] = useState<EventItem | null>(a?.link_kind === 'event' && a.link_target ? { id: a.link_target, title: 'Tournoi lié', starts_on: null, ends_on: null } : null);
  const [pin, setPin] = useState(a?.pin ? String(a.pin) : '');
  const [starts, setStarts] = useState(isoToLocalInput(a?.starts_at));
  const [ends, setEnds] = useState(isoToLocalInput(a?.ends_at));
  const [photo, setPhoto] = useState<{ action: 'keep' | 'remove' | 'set'; data?: string }>({ action: 'keep' });
  const { busy, notice, run } = useAction();
  const set = (k: string) => (e: { target: { value: string } }) => setV((s) => ({ ...s, [k]: e.target.value }));

  async function submit(e: FormEvent) {
    e.preventDefault();
    const target = linkKind === 'url' ? url.trim() : linkKind === 'player' ? player.trim() : linkKind === 'event' ? event?.id ?? '' : '';
    const all: Record<string, unknown> = {
      ...Object.fromEntries(FIELDS.map((f) => [f, v[f].trim() || null])),
      link_kind: linkKind || null,
      link_target: linkKind ? target || null : null,
      pin: pin ? Number(pin) : null,
      ends_at: localInputToIso(ends),
    };
    if (starts) all.starts_at = localInputToIso(starts);
    const fields = diffFields(a, all);
    if (photo.action === 'set') fields.photo_jpeg = photo.data;
    if (photo.action === 'remove') fields.photo_jpeg = null;
    const ok = await run('save', async () => {
      if (a && Object.keys(fields).length === 0) return;
      await rpc('bcr_admin_announcement_save_v1', a ? { p_id: a.id, p_revision: a.revision, p_fields: fields } : { p_fields: fields });
    }, 'Enregistré.');
    if (ok) onSaved();
  }

  return (
    <form className="card stack" onSubmit={submit}>
      <h2>{a ? 'Modifier l’annonce' : 'Nouvelle annonce (brouillon)'}</h2>
      <div className="grid2">
        <label>Titre (FR, 80 car.)<input required maxLength={80} value={v.title_fr} onChange={set('title_fr')} /></label>
        <label>Étiquette rouge (FR, 20 car.)<input maxLength={20} placeholder="NOUVEAU" value={v.label_fr} onChange={set('label_fr')} /></label>
      </div>
      <label>Texte (FR, 280 car.)<textarea maxLength={280} value={v.body_fr} onChange={set('body_fr')} /></label>
      <details>
        <summary>Version anglaise (facultative)</summary>
        <div className="stack" style={{ marginTop: '.5rem' }}>
          <div className="grid2">
            <label>Title<input maxLength={80} value={v.title_en} onChange={set('title_en')} /></label>
            <label>Label<input maxLength={20} value={v.label_en} onChange={set('label_en')} /></label>
          </div>
          <label>Text<textarea maxLength={280} value={v.body_en} onChange={set('body_en')} /></label>
        </div>
      </details>
      <div className="grid2">
        <label>Lien<select value={linkKind} onChange={(e) => setLinkKind(e.target.value)}>
          <option value="">Aucun</option><option value="url">Page web (https)</option><option value="player">Fiche d’un joueur</option><option value="event">Tournoi</option>
        </select></label>
        <label>Épingler (1 = en premier)<input type="number" min={1} max={99} value={pin} onChange={(e) => setPin(e.target.value)} /></label>
      </div>
      {linkKind === 'url' && <label>Adresse<input type="url" pattern="https://.*" required value={url} onChange={(e) => setUrl(e.target.value)} placeholder="https://" /></label>}
      {linkKind === 'player' && <label>Identifiant de la fiche<input required value={player} onChange={(e) => setPlayer(e.target.value)} placeholder="BCR-…" /></label>}
      {linkKind === 'event' && <EventPicker value={event} onChange={setEvent} />}
      <div className="grid2">
        <label>Début (heure de Montréal, vide = maintenant)<input type="datetime-local" value={starts} onChange={(e) => setStarts(e.target.value)} /></label>
        <label>Fin (facultative)<input type="datetime-local" value={ends} onChange={(e) => setEnds(e.target.value)} /></label>
      </div>
      <label>Photo de couverture (JPEG réduit à 300 Ko)
        <input type="file" accept="image/*" onChange={async (e) => {
          const f = e.target.files?.[0];
          if (!f) return;
          try { setPhoto({ action: 'set', data: await jpegBase64(f) }); } catch (err) { alert((err as Error).message); }
        }} />
      </label>
      {a?.photo_id && photo.action === 'keep' && <button type="button" className="link" onClick={() => setPhoto({ action: 'remove' })}>Retirer la photo actuelle</button>}
      {photo.action === 'remove' && <span className="small muted">La photo sera retirée.</span>}
      <Notice notice={notice} />
      <div className="row"><button className="primary" disabled={busy !== null}>Enregistrer</button><button type="button" onClick={onClose}>Annuler</button></div>
    </form>
  );
}
