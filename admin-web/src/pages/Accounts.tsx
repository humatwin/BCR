import { useState } from 'react';
import { rpc } from '../lib/api';
import { dateTime } from '../lib/format';
import { Badge, Empty, Loading, Notice, Page, Pager, useAction, useLoad } from '../components/ui';

interface Account {
  user_id: string; email: string; created_at: string; last_sign_in_at: string | null; confirmed: boolean;
  locale: string | null; age_band: string | null; suspended_at: string | null; is_admin: boolean; mfa: boolean;
  roles: string[]; profiles: { id_bcr: string; name: string; status: string }[];
}
interface Suspension { event_id: number; user_id: string; action: string; note: string | null; decided_at: string; currently_suspended: boolean }
const LIMIT = 25;
const ROLES: Record<string, string> = { athlete: 'Athlète', parent: 'Parent', coach: 'Entraîneur', photographer: 'Photographe', admin: 'Admin' };

export function Accounts() {
  const [input, setInput] = useState('');
  const [query, setQuery] = useState('');
  const [offset, setOffset] = useState(0);
  const list = useLoad(() => rpc<{ items: Account[] }>('bcr_admin_accounts_v1', { p_query: query || null, p_limit: LIMIT, p_offset: offset }), [query, offset]);
  const history = useLoad(() => rpc<{ items: Suspension[] }>('bcr_admin_account_suspensions_v1', { p_user: null, p_limit: 20, p_offset: 0 }), []);
  return (
    <Page title="Comptes" intro="Recherche par courriel ou identifiant. Un compte suspendu ne peut plus rien faire dans l'app ; un administrateur ne peut pas en suspendre un autre.">
      <form className="row" onSubmit={(e) => { e.preventDefault(); setQuery(input.trim()); setOffset(0); }}>
        <input style={{ maxWidth: 380 }} placeholder="Courriel ou identifiant de compte" value={input} onChange={(e) => setInput(e.target.value)} />
        <button>Chercher</button>
      </form>
      <Loading loading={list.loading} error={list.error} onRetry={list.reload} />
      {list.data && list.data.items.length === 0 && <Empty>Aucun compte.</Empty>}
      <div className="cards" style={{ marginTop: '.75rem' }}>
        {list.data?.items.map((a) => <AccountCard key={a.user_id} a={a} onDone={() => { void list.reload(); void history.reload(); }} />)}
      </div>
      {list.data && <Pager offset={offset} limit={LIMIT} count={list.data.items.length} onChange={setOffset} />}
      <h2 style={{ marginTop: '1.5rem' }}>Dernières suspensions</h2>
      <Loading loading={history.loading} error={history.error} onRetry={history.reload} />
      {history.data && history.data.items.length === 0 && <Empty>Aucune suspension.</Empty>}
      {history.data && history.data.items.length > 0 && (
        <table><thead><tr><th>Date</th><th>Compte</th><th>Action</th><th>Motif</th></tr></thead><tbody>
          {history.data.items.map((s) => <tr key={s.event_id}><td>{dateTime(s.decided_at)}</td><td className="small">{s.user_id}</td><td>{s.action === 'suspend' ? 'Suspendu' : 'Rétabli'}</td><td>{s.note ?? '—'}</td></tr>)}
        </tbody></table>
      )}
    </Page>
  );
}

function AccountCard({ a, onDone }: { a: Account; onDone: () => void }) {
  const [note, setNote] = useState('');
  const { busy, notice, run } = useAction();
  const act = (action: 'suspend' | 'restore') =>
    run(action, () => rpc('bcr_admin_account_suspend_v1', { p_user: a.user_id, p_action: action, p_note: note.trim() || null }), action === 'suspend' ? 'Compte suspendu.' : 'Compte rétabli.').then((d) => d && onDone());
  return (
    <article className="card stack">
      <div className="row">
        {a.suspended_at ? <Badge tone="danger">Suspendu depuis {dateTime(a.suspended_at)}</Badge> : <Badge tone="ok">Actif</Badge>}
        {!a.confirmed && <Badge tone="warn">Courriel non confirmé</Badge>}
        {a.roles.map((r) => <Badge key={r}>{ROLES[r] ?? r}</Badge>)}
        {a.is_admin && <Badge tone={a.mfa ? 'ok' : 'warn'}>{a.mfa ? '2FA active' : '2FA à activer'}</Badge>}
        {a.age_band && a.age_band !== 'adult' && <Badge tone="warn">Mineur ou âge inconnu</Badge>}
      </div>
      <h3>{a.email}</h3>
      <p className="small muted">Créé le {dateTime(a.created_at)} · dernière connexion {dateTime(a.last_sign_in_at)} · {a.user_id}</p>
      {a.profiles.length > 0 && <p className="small">Fiche : {a.profiles.map((p) => `${p.name} (${p.status === 'approved' ? 'approuvée' : 'déclarée'})`).join(', ')}</p>}
      {!a.is_admin && (
        <div className="row">
          <input style={{ maxWidth: 360 }} maxLength={500} placeholder={a.suspended_at ? 'Note (facultative)' : 'Motif (obligatoire pour suspendre)'} value={note} onChange={(e) => setNote(e.target.value)} />
          {a.suspended_at
            ? <button disabled={busy !== null} onClick={() => act('restore')}>Rétablir</button>
            : <button className="danger" disabled={busy !== null || !note.trim()} onClick={() => window.confirm(`Suspendre ${a.email} ?`) && act('suspend')}>Suspendre</button>}
        </div>
      )}
      <Notice notice={notice} />
    </article>
  );
}
