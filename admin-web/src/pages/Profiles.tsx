import { useState } from 'react';
import { rpc } from '../lib/api';
import { dateTime, shortId } from '../lib/format';
import { Badge, Empty, Loading, Notice, Page, useAction, useLoad } from '../components/ui';

interface Case { case_id: string; id_bcr: string; nom: string; status: string; requested_at: string; applicant: string; active_case: string | null }
interface Alert { id_bcr: string; name: string; accounts: number; failures: number; held_attempts: boolean; last_attempt: string; reasons: string[]; holder: string | null }
interface Locked { user_id: string; locked_until: string; failures_24h: number }

const REASONS: Record<string, string> = {
  no_match: 'nom ou numéro faux', held: 'fiche déjà détenue', closed: 'fiche fermée', name_conflict: 'nom différent', own_limit: 'limite du compte',
};

export function Profiles() {
  const [player, setPlayer] = useState('');
  const [search, setSearch] = useState('');
  const alerts = useLoad(() => rpc<{ profiles: Alert[]; locked_accounts: Locked[] }>('bcr_admin_claim_alerts_v1', { p_days: 30, p_limit: 25, p_offset: 0 }), []);
  const cases = useLoad(() => rpc<{ items: Case[] }>('bcr_admin_profile_cases_v1', { p_player: search || null, p_limit: 50, p_offset: 0 }), [search]);
  const reload = () => { void alerts.reload(); void cases.reload(); };
  return (
    <Page title="Fiches et usurpation" intro="Demandes d'examen manuel, alertes quand plusieurs comptes visent la même fiche, et liens à retirer. « Associée » n'est qu'une déclaration ; « Approuvée » est ta décision après vérification.">
      <h2>Alertes des 30 derniers jours</h2>
      <Loading loading={alerts.loading} error={alerts.error} onRetry={alerts.reload} />
      {alerts.data && alerts.data.profiles.length === 0 && <Empty>Aucune alerte.</Empty>}
      {alerts.data && alerts.data.profiles.length > 0 && (
        <table><thead><tr><th>Fiche</th><th>Comptes</th><th>Échecs</th><th>Motifs</th><th>Dernier essai</th><th /></tr></thead><tbody>
          {alerts.data.profiles.map((a) => (
            <tr key={a.id_bcr}>
              <td>{a.name}<br /><span className="small muted">{a.id_bcr}</span></td>
              <td>{a.accounts}</td><td>{a.failures}</td>
              <td>{a.reasons.map((r) => REASONS[r] ?? r).join(', ')}{a.held_attempts && <> <Badge tone="warn">vrai titulaire possible</Badge></>}</td>
              <td>{dateTime(a.last_attempt)}</td>
              <td><button onClick={() => { setPlayer(a.id_bcr); setSearch(a.id_bcr); }}>Voir les dossiers</button></td>
            </tr>
          ))}
        </tbody></table>
      )}
      {alerts.data && alerts.data.locked_accounts.length > 0 && (
        <p className="small muted">{alerts.data.locked_accounts.length} compte(s) bloqué(s) temporairement après trop d’échecs.</p>
      )}

      <h2 style={{ marginTop: '1.5rem' }}>Dossiers</h2>
      <form className="row" onSubmit={(e) => { e.preventDefault(); setSearch(player.trim()); }}>
        <input style={{ maxWidth: 380 }} placeholder="Identifiant de fiche BCR-… (vide = demandes en attente)" value={player} onChange={(e) => setPlayer(e.target.value)} />
        <button>Chercher</button>
        {search && <button type="button" className="link" onClick={() => { setPlayer(''); setSearch(''); }}>Demandes en attente</button>}
      </form>
      <Loading loading={cases.loading} error={cases.error} onRetry={cases.reload} />
      {cases.data && cases.data.items.length === 0 && <Empty>{search ? 'Aucun dossier pour cette fiche.' : 'Aucune demande en attente.'}</Empty>}
      <div className="cards" style={{ marginTop: '.75rem' }}>
        {cases.data?.items.map((c) => <CaseCard key={c.case_id} c={c} onDone={reload} />)}
      </div>
    </Page>
  );
}

function CaseCard({ c, onDone }: { c: Case; onDone: () => void }) {
  const { busy, notice, run } = useAction();
  const [evidence] = useState(() => crypto.randomUUID());
  const decide = (action: 'approve' | 'reject' | 'detach', text: string) => {
    const warn = action === 'approve' && c.active_case ? '\nLa fiche est déjà liée à un autre compte : ce lien sera retiré.' : '';
    if (!window.confirm(`${text}${warn}\n\nRéférence de preuve à noter dans ton dossier : ${evidence}`)) return;
    void run(action, () => rpc('bcr_admin_review_profile_v1', { p_case: c.case_id, p_action: action, p_evidence: evidence, p_expected_owner: c.active_case }), 'Décision enregistrée.').then((d) => d && onDone());
  };
  const tone = c.status === 'approved' ? 'ok' : c.status === 'pending' ? 'warn' : 'neutral';
  const label: Record<string, string> = { pending: 'En attente', linked: 'Associée (déclaration)', approved: 'Approuvée' };
  return (
    <article className="card stack">
      <div className="row"><Badge tone={tone}>{label[c.status] ?? c.status}</Badge><span className="muted small">{dateTime(c.requested_at)}</span></div>
      <h3>{c.nom}</h3>
      <p className="small muted">Fiche {c.id_bcr} · compte {shortId(c.applicant)}{c.active_case && c.active_case !== c.case_id ? ' · fiche déjà liée à un autre compte' : ''}</p>
      <div className="row">
        {c.status === 'pending' && <button className="primary" disabled={busy !== null} onClick={() => decide('approve', `Approuver la fiche ${c.nom} pour ce compte ?`)}>Approuver</button>}
        {c.status === 'pending' && <button disabled={busy !== null} onClick={() => decide('reject', 'Refuser cette demande ?')}>Refuser</button>}
        {c.status !== 'pending' && <button className="danger" disabled={busy !== null} onClick={() => decide('detach', `Retirer le lien entre ${c.nom} et ce compte ? Aucune reprise automatique ne sera possible.`)}>Retirer le lien</button>}
      </div>
      <Notice notice={notice} />
    </article>
  );
}
