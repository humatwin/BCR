import { useState } from 'react';
import { rpc } from '../lib/api';
import { dateTime, day } from '../lib/format';
import { Badge, Empty, Loading, Notice, Page, Pager, Tabs, useAction, useLoad } from '../components/ui';

interface Report {
  report_id: string; event: string; day: string; match: string; id_bcr: string; name: string; reason: string; note: string | null;
  status: string; created_at: string; decided_at: string | null; decision_note: string | null; still_published: boolean;
  source: { state?: string; changed_since_report?: boolean } | null;
}
type Status = 'open' | 'confirmed' | 'rejected' | 'withdrawn';
const LIMIT = 25;
const REASONS: Record<string, string> = { not_me: 'Ce n’est pas moi', wrong_score: 'Score erroné', wrong_players: 'Mauvais joueurs', other: 'Autre' };

export function MatchReports() {
  const [status, setStatus] = useState<Status>('open');
  const [offset, setOffset] = useState(0);
  const list = useLoad(() => rpc<{ items: Report[] }>('bcr_admin_match_reports_v1', { p_status: status, p_limit: LIMIT, p_offset: offset }), [status, offset]);
  return (
    <Page title="Signalements de match" intro="Erreurs signalées par le titulaire d'une fiche. Ta décision ne modifie jamais un résultat : la correction vient de tournamentsoftware.">
      <Tabs value={status} onChange={(v) => { setStatus(v); setOffset(0); }} options={[['open', 'Ouverts'], ['confirmed', 'Confirmés'], ['rejected', 'Rejetés'], ['withdrawn', 'Retirés']]} />
      <Loading loading={list.loading} error={list.error} onRetry={list.reload} />
      {list.data && list.data.items.length === 0 && <Empty>Aucun signalement.</Empty>}
      <div className="cards">{list.data?.items.map((r) => <ReportCard key={r.report_id} r={r} onDone={list.reload} />)}</div>
      {list.data && <Pager offset={offset} limit={LIMIT} count={list.data.items.length} onChange={setOffset} />}
    </Page>
  );
}

function ReportCard({ r, onDone }: { r: Report; onDone: () => void }) {
  const [note, setNote] = useState('');
  const { busy, notice, run } = useAction();
  const decide = (action: 'confirm' | 'reject') =>
    run(action, () => rpc('bcr_admin_review_match_report_v1', { p_report: r.report_id, p_action: action, p_note: note.trim() || null }), 'Décision enregistrée.').then((d) => d && onDone());
  return (
    <article className="card stack">
      <div className="row"><Badge tone={r.status === 'open' ? 'warn' : 'neutral'}>{REASONS[r.reason] ?? r.reason}</Badge>
        {r.source?.changed_since_report && <Badge tone="ok">Nouvelle version à la source</Badge>}
        {!r.still_published && <Badge>Plus dans les stats</Badge>}
        <span className="muted small">{dateTime(r.created_at)}</span></div>
      <h3>{r.name}</h3>
      <p className="small muted">Match {r.match} du {day(r.day)} · tournoi {r.event}</p>
      {r.note && <p>« {r.note} »</p>}
      {r.decision_note && <p className="small muted">Ta note : {r.decision_note}</p>}
      {r.status === 'open' && (
        <>
          <label>Note (facultative, envoyée avec la décision)<input maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} /></label>
          <div className="row">
            <button className="primary" disabled={busy !== null} onClick={() => decide('confirm')}>Confirmer l’erreur</button>
            <button disabled={busy !== null} onClick={() => decide('reject')}>Rejeter</button>
          </div>
        </>
      )}
      <Notice notice={notice} />
    </article>
  );
}
