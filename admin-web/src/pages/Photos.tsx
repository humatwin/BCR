import { useState, type FormEvent } from 'react';
import { rpc } from '../lib/api';
import { dateTime } from '../lib/format';
import { Badge, Empty, Loading, Notice, Page, Pager, Tabs, useAction, useLoad } from '../components/ui';

interface Takedown {
  request_id: string; media_id: string; id_bcr: string; player_name: string; requester_minor: boolean; reason: string; note: string | null;
  status: string; held: boolean; created_at: string; decided_at: string | null; other_pending: number;
  photo: { state: string; visible: boolean; held: boolean; suspended: boolean };
}
type Status = 'pending' | 'accepted' | 'rejected' | 'withdrawn';
const LIMIT = 20;
const REASONS: Record<string, string> = { not_me: 'Ce n’est pas moi', privacy: 'Vie privée', minor: 'Mineur', inappropriate: 'Inappropriée', other: 'Autre' };

export function Photos() {
  const [status, setStatus] = useState<Status>('pending');
  const [offset, setOffset] = useState(0);
  const list = useLoad(() => rpc<{ items: Takedown[] }>('bcr_admin_takedowns_v1', { p_status: status, p_limit: LIMIT, p_offset: offset }), [status, offset]);
  return (
    <Page title="Photos" intro="Demandes de retrait d'une photo par le titulaire d'une fiche. Accepter suspend la photo (réversible) ; l'auteur garde son original. Une photo visée par un mineur est masquée dès la demande.">
      <Tabs value={status} onChange={(v) => { setStatus(v); setOffset(0); }} options={[['pending', 'En attente'], ['accepted', 'Acceptées'], ['rejected', 'Refusées'], ['withdrawn', 'Annulées']]} />
      <Loading loading={list.loading} error={list.error} onRetry={list.reload} />
      {list.data && list.data.items.length === 0 && <Empty>Aucune demande.</Empty>}
      <div className="cards">{list.data?.items.map((t) => <TakedownCard key={t.request_id} t={t} onDone={list.reload} />)}</div>
      {list.data && <Pager offset={offset} limit={LIMIT} count={list.data.items.length} onChange={setOffset} />}
      <SuspendById />
    </Page>
  );
}

function TakedownCard({ t, onDone }: { t: Takedown; onDone: () => void }) {
  const { busy, notice, run } = useAction();
  const decide = (d: 'accept' | 'reject') =>
    run(d, () => rpc('bcr_admin_takedown_decide_v1', { p_request: t.request_id, p_decision: d }), 'Décision enregistrée.').then((ok) => ok && onDone());
  return (
    <article className="card stack">
      <div className="row"><Badge tone="warn">{REASONS[t.reason] ?? t.reason}</Badge>
        {t.requester_minor && <Badge tone="danger">Demandeur mineur</Badge>}
        {t.photo.suspended ? <Badge>Photo suspendue</Badge> : t.photo.held ? <Badge tone="warn">Photo masquée</Badge> : t.photo.visible ? <Badge tone="ok">Photo visible</Badge> : <Badge>Photo non publiée</Badge>}
        {t.other_pending > 0 && <Badge>{t.other_pending} autre(s) demande(s)</Badge>}
        <span className="muted small">{dateTime(t.created_at)}</span></div>
      <h3>{t.player_name}</h3>
      <p className="small muted">Photo {t.media_id} · fiche {t.id_bcr}</p>
      {t.note && <p>« {t.note} »</p>}
      {t.status === 'pending' && (
        <div className="row">
          <button className="primary" disabled={busy !== null} onClick={() => decide('accept')}>Accepter (suspendre la photo)</button>
          <button disabled={busy !== null} onClick={() => decide('reject')}>Refuser</button>
        </div>
      )}
      <Notice notice={notice} />
    </article>
  );
}

function SuspendById() {
  const [id, setId] = useState('');
  const { busy, notice, run } = useAction();
  const go = (action: 'suspend' | 'restore') => (e?: FormEvent) => {
    e?.preventDefault();
    void run(action, () => rpc('bcr_admin_media_v1', { p_media: id.trim(), p_action: action }), action === 'suspend' ? 'Photo suspendue.' : 'Photo rétablie.');
  };
  return (
    <form className="card stack" style={{ marginTop: '1.5rem' }} onSubmit={go('suspend')}>
      <h2>Suspendre ou rétablir une photo</h2>
      <label>Identifiant de la photo<input required pattern="[0-9a-fA-F-]{36}" value={id} onChange={(e) => setId(e.target.value)} /></label>
      <div className="row"><button className="danger" disabled={busy !== null}>Suspendre</button><button type="button" disabled={busy !== null || !id} onClick={() => go('restore')()}>Rétablir</button></div>
      <Notice notice={notice} />
    </form>
  );
}
