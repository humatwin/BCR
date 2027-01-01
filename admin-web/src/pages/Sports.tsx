import { useState } from 'react';
import { rpc } from '../lib/api';
import { day } from '../lib/format';
import { Badge, Empty, Loading, Notice, Page, Pager, Tabs, useAction, useLoad } from '../components/ui';

type Tab = 'disciplines' | 'events' | 'genders';

export function Sports() {
  const [tab, setTab] = useState<Tab>('disciplines');
  return (
    <Page title="Réglages sportifs" intro="Décisions qui alimentent la cote et les classements BCR. Elles s'appliquent à la prochaine actualisation des statistiques.">
      <Tabs value={tab} onChange={setTab} options={[['disciplines', 'Tableaux à classer'], ['events', 'Tournois pour la cote'], ['genders', 'Sexe pour les classements']]} />
      {tab === 'disciplines' && <Disciplines />}
      {tab === 'events' && <RatingEvents />}
      {tab === 'genders' && <Genders />}
    </Page>
  );
}

interface Discipline { label: string; kind: string | null; gender: string | null; age: string | null; matches: number; per_side: number; classified_by: string | null }
const LIMIT = 50;

function Disciplines() {
  const [all, setAll] = useState(false);
  const [offset, setOffset] = useState(0);
  const list = useLoad(() => rpc<{ items: Discipline[] }>('bcr_admin_disciplines_v1', { p_unclassified: !all, p_limit: LIMIT, p_offset: offset }), [all, offset]);
  return (
    <>
      <label className="check"><input type="checkbox" checked={all} onChange={(e) => { setAll(e.target.checked); setOffset(0); }} /> Montrer aussi les tableaux déjà classés</label>
      <Loading loading={list.loading} error={list.error} onRetry={list.reload} />
      {list.data && list.data.items.length === 0 && <Empty>Aucun tableau à classer.</Empty>}
      {list.data && list.data.items.length > 0 && (
        <table><thead><tr><th>Libellé source</th><th>Matchs</th><th>Joueurs par côté</th><th>Classement</th></tr></thead>
          <tbody>{list.data.items.map((d) => <DisciplineRow key={d.label} d={d} />)}</tbody></table>
      )}
      {list.data && <Pager offset={offset} limit={LIMIT} count={list.data.items.length} onChange={setOffset} />}
    </>
  );
}

function DisciplineRow({ d }: { d: Discipline }) {
  const [kind, setKind] = useState(d.kind ?? '');
  const [gender, setGender] = useState(d.gender ?? '');
  const [age, setAge] = useState(d.age ?? '');
  const { busy, notice, run } = useAction();
  return (
    <tr>
      <td>{d.label}{d.classified_by && <> <Badge>{d.classified_by === 'admin' ? 'par toi' : 'règle'}</Badge></>}</td>
      <td>{d.matches}</td><td>{d.per_side}</td>
      <td>
        <div className="row">
          <select value={kind} onChange={(e) => setKind(e.target.value)} style={{ width: 'auto' }}>
            <option value="">Type…</option><option value="singles">Simple</option><option value="doubles">Double</option><option value="mixed">Mixte</option>
          </select>
          <select value={gender} onChange={(e) => setGender(e.target.value)} style={{ width: 'auto' }}>
            <option value="">Sexe…</option><option value="men">Hommes</option><option value="women">Femmes</option><option value="mixed">Mixte</option>
          </select>
          <input placeholder="Âge (U15…)" value={age} onChange={(e) => setAge(e.target.value)} style={{ width: 110 }} />
          <button disabled={busy !== null || !kind} onClick={() => run('save', () => rpc('bcr_admin_set_discipline_v1', { p_label: d.label, p_kind: kind, p_gender: gender || null, p_age: age.trim().toUpperCase() || null }), 'Classé.')}>Enregistrer</button>
        </div>
        <Notice notice={notice} />
      </td>
    </tr>
  );
}

interface RatingEvent { event: string; title: string; organizer: string | null; first_day: string; last_day: string; matches: number; included: boolean; body: string | null; status: string; decided_by: string | null }

function RatingEvents() {
  const [status, setStatus] = useState<'pending' | 'included' | 'excluded' | 'all'>('pending');
  const [offset, setOffset] = useState(0);
  const list = useLoad(() => rpc<{ items: RatingEvent[] }>('bcr_admin_rating_events_v1', { p_status: status, p_limit: LIMIT, p_offset: offset }), [status, offset]);
  return (
    <>
      <Tabs value={status} onChange={(v) => { setStatus(v); setOffset(0); }} options={[['pending', 'En attente'], ['included', 'Comptent'], ['excluded', 'Exclus'], ['all', 'Tous']]} />
      <p className="small muted">Les tournois de Badminton Canada, des fédérations provinciales (dont Badminton Québec et ses ABC) et du RSEQ comptent pour la cote.</p>
      <Loading loading={list.loading} error={list.error} onRetry={list.reload} />
      {list.data && list.data.items.length === 0 && <Empty>Aucun tournoi.</Empty>}
      {list.data && list.data.items.length > 0 && (
        <table><thead><tr><th>Tournoi</th><th>Dates</th><th>Matchs</th><th>État</th><th>Décision</th></tr></thead>
          <tbody>{list.data.items.map((e) => <EventRow key={e.event} e={e} onDone={list.reload} />)}</tbody></table>
      )}
      {list.data && <Pager offset={offset} limit={LIMIT} count={list.data.items.length} onChange={setOffset} />}
    </>
  );
}

function EventRow({ e, onDone }: { e: RatingEvent; onDone: () => void }) {
  const [body, setBody] = useState(e.body ?? 'quebec');
  const { busy, notice, run } = useAction();
  const set = (action: 'include' | 'exclude' | 'reset') =>
    run(action, () => rpc('bcr_admin_set_rating_event_v1', { p_event: e.event, p_action: action, p_body: action === 'include' ? body : null, p_note: null }), 'Enregistré.').then((d) => d && onDone());
  return (
    <tr>
      <td>{e.title}<br /><span className="small muted">{e.organizer ?? 'organisateur inconnu'}</span></td>
      <td className="small">{day(e.first_day)} – {day(e.last_day)}</td>
      <td>{e.matches}</td>
      <td>{e.status === 'included' ? <Badge tone="ok">Compte ({e.body})</Badge> : e.status === 'excluded' ? <Badge>Exclu</Badge> : <Badge tone="warn">En attente</Badge>}</td>
      <td>
        <div className="row">
          <select value={body} onChange={(x) => setBody(x.target.value)} style={{ width: 'auto' }}>
            <option value="canada">Badminton Canada</option><option value="quebec">Badminton Québec</option><option value="provincial">Autre fédération provinciale</option><option value="rseq">RSEQ</option>
          </select>
          <button disabled={busy !== null} onClick={() => set('include')}>Compte</button>
          <button disabled={busy !== null} onClick={() => set('exclude')}>Exclure</button>
          {e.decided_by === 'admin' && <button className="link" disabled={busy !== null} onClick={() => set('reset')}>Revenir à la règle</button>}
        </div>
        <Notice notice={notice} />
      </td>
    </tr>
  );
}

interface Gender { id_bcr: string; name: string; state: string; gender: string | null; matches: number; men_draws: number; women_draws: number; abc_gender: string | null; decision: string | null }

function Genders() {
  const [status, setStatus] = useState<'review' | 'unknown' | 'conflict' | 'admin' | 'all'>('conflict');
  const [offset, setOffset] = useState(0);
  const list = useLoad(() => rpc<{ items: Gender[] }>('bcr_admin_ranking_genders_v1', { p_status: status, p_limit: LIMIT, p_offset: offset }), [status, offset]);
  return (
    <>
      <Tabs value={status} onChange={(v) => { setStatus(v); setOffset(0); }} options={[['conflict', 'En conflit'], ['unknown', 'Inconnus'], ['review', 'À revoir'], ['admin', 'Décidés par toi'], ['all', 'Tous']]} />
      <p className="small muted">Sans sexe connu, un joueur reste hors des listes simple et double.</p>
      <Loading loading={list.loading} error={list.error} onRetry={list.reload} />
      {list.data && list.data.items.length === 0 && <Empty>Aucun joueur.</Empty>}
      {list.data && list.data.items.length > 0 && (
        <table><thead><tr><th>Joueur</th><th>Indices</th><th>Matchs</th><th>Décision</th></tr></thead>
          <tbody>{list.data.items.map((g) => <GenderRow key={g.id_bcr} g={g} onDone={list.reload} />)}</tbody></table>
      )}
      {list.data && <Pager offset={offset} limit={LIMIT} count={list.data.items.length} onChange={setOffset} />}
    </>
  );
}

function GenderRow({ g, onDone }: { g: Gender; onDone: () => void }) {
  const { busy, notice, run } = useAction();
  const set = (gender: string) =>
    run(gender, () => rpc('bcr_admin_set_ranking_gender_v1', { p_player: g.id_bcr, p_gender: gender, p_note: null }), 'Enregistré.').then((d) => d && onDone());
  return (
    <tr>
      <td>{g.name}<br /><span className="small muted">{g.id_bcr}</span></td>
      <td className="small">Tableaux hommes {g.men_draws} · femmes {g.women_draws}{g.abc_gender ? ` · ABC ${g.abc_gender}` : ''}</td>
      <td>{g.matches}</td>
      <td>
        <div className="row">
          <button disabled={busy !== null} onClick={() => set('men')}>Homme</button>
          <button disabled={busy !== null} onClick={() => set('women')}>Femme</button>
          <button disabled={busy !== null} onClick={() => set('none')}>Hors listes</button>
          {g.decision && <button className="link" disabled={busy !== null} onClick={() => set('reset')}>Annuler</button>}
        </div>
        <Notice notice={notice} />
      </td>
    </tr>
  );
}
