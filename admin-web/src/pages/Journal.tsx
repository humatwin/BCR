import { useEffect, useState, type FormEvent } from 'react';
import { rpc } from '../lib/api';
import { dateTime, isoToLocalInput, localInputToIso } from '../lib/format';
import {
  announceText, coverCandidates, editable, formFrom, journalPatch, listLabel, stateOf, toggleHidden,
  type JournalContent, type JournalEdition, type JournalForm, type RankingList,
} from '../lib/journal';
import { Badge, Empty, Loading, Notice, Page, Pager, useAction, useLoad } from '../components/ui';

// Journal BCR mensuel (migration 44) : générer le brouillon d'un mois, le relire et l'éditer, puis le programmer.
// Une édition programmée paraît seule à l'heure prévue ; après parution elle est figée (la retirer au besoin).
const LIMIT = 12;

export function Journal() {
  const [offset, setOffset] = useState(0);
  const [open, setOpen] = useState<string | null>(null);
  const [month, setMonth] = useState('');
  const list = useLoad(
    () => rpc<{ items: JournalEdition[]; total: number; suggested_month: string | null }>('bcr_admin_journal_v1', { p_limit: LIMIT, p_offset: offset }),
    [offset],
  );
  const { busy, notice, run } = useAction();
  const target = month ? `${month}-01` : list.data?.suggested_month ?? '';

  async function generate() {
    let id = '';
    const ok = await run('generate', async () => {
      const r = await rpc<{ edition: JournalEdition }>('bcr_admin_journal_generate_v1', { p_month: target });
      id = r.edition.id;
    }, 'Brouillon créé à partir des données validées.');
    if (ok) { setMonth(''); await list.reload(); setOpen(id); }
  }

  return (
    <Page
      title="Journal BCR"
      intro="Une édition par mois, parution par défaut le 1er du mois suivant à 19 h (heure de Montréal). Le contenu est calculé sur les matchs validés, puis figé dans l’édition."
    >
      <div className="card stack">
        <h2>Nouvelle édition</h2>
        <div className="row">
          <label>Mois<input type="month" value={month || (list.data?.suggested_month ?? '').slice(0, 7)} onChange={(e) => setMonth(e.target.value)} /></label>
          <button className="primary" disabled={!target || busy !== null} onClick={generate}>
            {busy === 'generate' ? 'Génération…' : 'Générer le brouillon'}
          </button>
        </div>
        <p className="muted small">Un mois déjà généré se régénère depuis sa fiche (titre, couverture et légendes sont conservés).</p>
        <Notice notice={notice} />
      </div>
      <Loading loading={list.loading} error={list.error} onRetry={list.reload} />
      {list.data && list.data.items.length === 0 && <Empty>Aucune édition pour l’instant.</Empty>}
      <div className="cards">
        {list.data?.items.map((e) => (
          <article key={e.id} className="card stack">
            <EditionHead e={e} />
            <div className="row">
              <button onClick={() => setOpen(open === e.id ? null : e.id)}>{open === e.id ? 'Fermer' : editable(e) ? 'Ouvrir et éditer' : 'Ouvrir'}</button>
            </div>
            {open === e.id && <Editor id={e.id} onChange={list.reload} />}
          </article>
        ))}
      </div>
      {list.data && <Pager offset={offset} limit={LIMIT} count={list.data.items.length} onChange={setOffset} />}
    </Page>
  );
}

function EditionHead({ e }: { e: JournalEdition }) {
  const s = stateOf(e);
  return (
    <>
      <div className="row">
        <Badge tone={s.tone}>{s.label}</Badge>
        <span className="muted small">{e.published ? 'Parue le' : 'Parution'} {dateTime(e.publish_at)} · révision {e.revision}</span>
      </div>
      <h3>{e.title_fr}</h3>
      <p className="muted small">
        {e.counts.matches ?? 0} matchs validés · {e.counts.mentions} mentions · {e.counts.highlights} moments forts · généré {dateTime(e.generated_at)}
      </p>
      {announceText(e, dateTime) && <p className="muted small">{announceText(e, dateTime)}</p>}
    </>
  );
}

interface Detail { edition: JournalEdition; content: JournalContent; preview: Record<string, unknown> }

function Editor({ id, onChange }: { id: string; onChange: () => void }) {
  const d = useLoad(() => rpc<Detail>('bcr_admin_journal_get_v1', { p_edition: id }), [id]);
  if (!d.data) return <Loading loading={d.loading} error={d.error} onRetry={d.reload} />;
  const refresh = async () => { await d.reload(); onChange(); };
  return <EditorBody key={d.data.edition.revision} detail={d.data} onChange={refresh} />;
}

function EditorBody({ detail, onChange }: { detail: Detail; onChange: () => Promise<void> }) {
  const e = detail.edition;
  const c = detail.content;
  const [f, setF] = useState<JournalForm>(() => formFrom(e));
  const [log, setLog] = useState<{ action: string; revision: number; at: string }[] | null>(null);
  const [showPreview, setShowPreview] = useState(false);
  const { busy, notice, run } = useAction();
  const canEdit = editable(e);
  const patch = journalPatch(e, f);
  const dirty = Object.keys(patch).length > 0;
  const set = (k: keyof JournalForm) => (ev: { target: { value: string } }) => setF((s) => ({ ...s, [k]: ev.target.value }));
  const hide = (hid: string) => setF((s) => ({ ...s, hidden: toggleHidden(s.hidden, hid) }));
  const caption = (cid: string, lang: 'fr' | 'en', v: string) =>
    setF((s) => ({ ...s, captions: { ...s.captions, [cid]: { ...s.captions[cid], [lang]: v } } }));

  useEffect(() => setLog(null), [e.revision]);

  async function save(ev?: FormEvent) {
    ev?.preventDefault();
    if (!dirty) return;
    if (await run('save', () => rpc('bcr_admin_journal_save_v1', { p_edition: e.id, p_revision: e.revision, p_patch: patch }), 'Enregistré.')) await onChange();
  }
  const state = async (action: string, ok: string) => {
    if (await run(action, () => rpc('bcr_admin_journal_state_v1', { p_edition: e.id, p_revision: e.revision, p_action: action }), ok)) await onChange();
  };
  const regenerate = async () => {
    if (await run('regenerate', () => rpc('bcr_admin_journal_generate_v1', { p_month: e.month, p_revision: e.revision }), 'Contenu recalculé.')) await onChange();
  };
  const players = coverCandidates(c);
  const clips = c.highlights ?? [];

  return (
    <div className="stack">
      {!canEdit && <p className="notice">{e.state === 'withdrawn' ? 'Édition retirée : remets-la en brouillon pour la modifier.' : 'Édition parue : elle est figée. La retirer la cache aussitôt des lecteurs.'}</p>}
      <form className="stack" onSubmit={save}>
        <fieldset disabled={!canEdit || busy !== null} className="stack">
          <div className="grid2">
            <label>Titre (FR, 80 car.)<input required maxLength={80} value={f.title_fr} onChange={set('title_fr')} /></label>
            <label>Title (EN, facultatif)<input maxLength={80} value={f.title_en} onChange={set('title_en')} /></label>
          </div>
          <div className="grid2">
            <label>Introduction (FR, 600 car.)<textarea maxLength={600} value={f.intro_fr} onChange={set('intro_fr')} /></label>
            <label>Introduction (EN)<textarea maxLength={600} value={f.intro_en} onChange={set('intro_en')} /></label>
          </div>
          <h4>Couverture</h4>
          <div className="grid2">
            <label>Joueur ou joueuse<select value={f.cover_player} onChange={set('cover_player')}>
              <option value="">Aucun</option>
              {f.cover_player && !players.some((p) => p.id_bcr === f.cover_player) && <option value={f.cover_player}>{e.cover.player_name ?? f.cover_player}</option>}
              {players.map((p) => <option key={p.id_bcr} value={p.id_bcr}>{p.name}</option>)}
            </select></label>
            <label>Moment fort<select value={f.cover_clip} onChange={set('cover_clip')}>
              <option value="">Aucun</option>
              {clips.map((h) => <option key={h.id} value={h.id.slice(10)}>{clipTitle(h.clip) || h.id.slice(10, 18)}</option>)}
            </select></label>
          </div>
          <div className="grid2">
            <label>Légende (FR, 160 car.)<input maxLength={160} value={f.cover_caption_fr} onChange={set('cover_caption_fr')} /></label>
            <label>Caption (EN)<input maxLength={160} value={f.cover_caption_en} onChange={set('cover_caption_en')} /></label>
          </div>
          <label>Parution (heure de Montréal, après la fin du mois)
            <input type="datetime-local" value={isoToLocalInput(f.publish_at)} onChange={(ev) => setF((s) => ({ ...s, publish_at: localInputToIso(ev.target.value) }))} />
          </label>

          <h4>Mentions du mois</h4>
          {(c.mentions ?? []).length === 0 && <Empty>Aucune mention ce mois-ci.</Empty>}
          {(c.mentions ?? []).map((m) => (
            <div key={m.id} className={f.hidden.includes(m.id) ? 'card stack muted' : 'card stack'}>
              <label className="row"><input type="checkbox" checked={!f.hidden.includes(m.id)} onChange={() => hide(m.id)} />
                <b>{m.title.fr}{m.rank > 1 ? ` (${m.rank})` : ''}</b> · {m.players.map((p) => p.name).join(' / ')} <span className="muted small">{m.detail.fr}</span></label>
              <div className="grid2">
                <input placeholder="Légende (FR, facultative)" maxLength={280} value={f.captions[m.id]?.fr ?? ''} onChange={(ev) => caption(m.id, 'fr', ev.target.value)} />
                <input placeholder="Caption (EN)" maxLength={280} value={f.captions[m.id]?.en ?? ''} onChange={(ev) => caption(m.id, 'en', ev.target.value)} />
              </div>
            </div>
          ))}

          <h4>Classements</h4>
          <Lists title="Élite Canada" lists={c.rankings?.elite ?? []} hidden={f.hidden} onToggle={hide} />
          {(c.rankings?.provinces ?? []).map((p) => <Lists key={p.area} title={`Meneurs · ${p.place?.fr ?? p.area}`} lists={p.lists} hidden={f.hidden} onToggle={hide} />)}
          {(c.rankings?.ages ?? []).map((a) => <Lists key={a.age} title={`Meneurs ${a.age}`} lists={a.lists} hidden={f.hidden} onToggle={hide} />)}

          <h4>Moments forts</h4>
          {clips.length === 0 && <Empty>Aucun moment fort publié ce mois-ci.</Empty>}
          {clips.map((h) => (
            <div key={h.id} className="stack">
              <label className="row"><input type="checkbox" checked={!f.hidden.includes(h.id)} onChange={() => hide(h.id)} /> {clipTitle(h.clip) || h.id}</label>
              <input placeholder="Légende (FR, facultative)" maxLength={280} value={f.captions[h.id]?.fr ?? ''} onChange={(ev) => caption(h.id, 'fr', ev.target.value)} />
            </div>
          ))}
        </fieldset>
        <Notice notice={notice} />
        <div className="row">
          {canEdit && <button className="primary" disabled={!dirty || busy !== null}>{busy === 'save' ? 'Enregistrement…' : 'Enregistrer'}</button>}
          {canEdit && dirty && <button type="button" disabled={busy !== null} onClick={() => setF(formFrom(e))}>Annuler les changements</button>}
          {e.state === 'draft' && <button type="button" disabled={busy !== null || dirty} onClick={regenerate} title="Recalcule classements, mentions et moments forts">Régénérer le contenu</button>}
          {e.state === 'draft' && <button type="button" className="primary" disabled={busy !== null || dirty} onClick={() => state('schedule', `Programmée : parution ${dateTime(e.publish_at)}.`)}>Programmer la parution</button>}
          {e.state === 'scheduled' && !e.published && <button type="button" disabled={busy !== null} onClick={() => state('unschedule', 'Remise en brouillon.')}>Déprogrammer</button>}
          {e.state === 'scheduled' && <button type="button" className="danger" disabled={busy !== null}
            onClick={() => window.confirm('Retirer cette édition ? Elle disparaît aussitôt de l’app.') && state('withdraw', 'Édition retirée.')}>Retirer</button>}
          {e.state === 'withdrawn' && <button type="button" disabled={busy !== null} onClick={() => state('restore', 'Remise en brouillon.')}>Remettre en brouillon</button>}
          <button type="button" className="link" onClick={() => setShowPreview(!showPreview)}>{showPreview ? 'Masquer l’aperçu' : 'Aperçu lecteur'}</button>
          <button type="button" className="link" onClick={async () => setLog(log ? null : (await rpc<{ items: { action: string; revision: number; at: string }[] }>('bcr_admin_journal_log_v1', { p_edition: e.id })).items)}>Historique</button>
        </div>
        {dirty && <p className="muted small">Enregistre avant de programmer ou de régénérer.</p>}
      </form>
      {showPreview && <Preview p={detail.preview} />}
      {log && <ul className="small muted">{log.map((l, i) => <li key={i}>{ACTIONS[l.action] ?? l.action} · révision {l.revision} · {dateTime(l.at)}</li>)}</ul>}
    </div>
  );
}

const ACTIONS: Record<string, string> = {
  generate: 'Génération', regenerate: 'Régénération', save: 'Modification', schedule: 'Programmation',
  unschedule: 'Déprogrammation', withdraw: 'Retrait', restore: 'Remise en brouillon',
};

function clipTitle(clip: Record<string, unknown> | null): string {
  if (!clip) return '';
  const t = clip.title ?? clip.caption ?? clip.label;
  if (typeof t === 'string') return t;
  if (t && typeof t === 'object' && typeof (t as { fr?: unknown }).fr === 'string') return (t as { fr: string }).fr;
  return '';
}

function Lists({ title, lists, hidden, onToggle }: { title: string; lists: RankingList[]; hidden: string[]; onToggle: (id: string) => void }) {
  if (lists.length === 0) return null;
  return (
    <details>
      <summary>{title} <span className="muted small">({lists.filter((l) => !hidden.includes(l.id)).length}/{lists.length} affichés)</span></summary>
      <div className="stack" style={{ marginTop: '.5rem' }}>
        {lists.map((l) => (
          <div key={l.id} className={hidden.includes(l.id) ? 'muted' : ''}>
            <label className="row"><input type="checkbox" checked={!hidden.includes(l.id)} onChange={() => onToggle(l.id)} /> <b>{listLabel(l)}</b></label>
            <ol className="small">{l.items.map((i) => <li key={i.rank}>{i.name}{i.province ? ` (${i.province})` : ''}</li>)}</ol>
          </div>
        ))}
      </div>
    </details>
  );
}

// Aperçu tel que les lecteurs le recevront (éléments masqués retirés, légendes appliquées), d'après la dernière version enregistrée.
function Preview({ p }: { p: Record<string, unknown> }) {
  const v = p as { title?: { fr: string }; intro?: { fr: string } | null; cover?: { player?: { name: string } | null; caption?: { fr: string } | null } | null;
    mentions?: { id: string; title: { fr: string }; players: { name: string }[]; detail: { fr: string }; caption?: { fr: string } }[];
    rankings?: { elite: RankingList[] } };
  return (
    <div className="card stack">
      <p className="muted small">Aperçu de la dernière version enregistrée.</p>
      <h2>{v.title?.fr}</h2>
      {v.cover && <p><b>Couverture :</b> {v.cover.player?.name ?? '—'} {v.cover.caption && <i>« {v.cover.caption.fr} »</i>}</p>}
      {v.intro && <p style={{ whiteSpace: 'pre-line' }}>{v.intro.fr}</p>}
      <ul>{v.mentions?.map((m) => <li key={m.id}><b>{m.title.fr}</b> · {m.players.map((x) => x.name).join(' / ')} · {m.detail.fr}{m.caption ? ` · « ${m.caption.fr} »` : ''}</li>)}</ul>
      {v.rankings?.elite.map((l) => <p key={l.id} className="small"><b>{listLabel(l)} :</b> {l.items.slice(0, 3).map((i) => `${i.rank}. ${i.name}`).join(', ')}</p>)}
    </div>
  );
}
