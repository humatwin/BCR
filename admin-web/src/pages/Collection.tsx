import { rpc } from '../lib/api';
import { dateTime, day } from '../lib/format';
import { Badge, Empty, Loading, Page, useLoad } from '../components/ui';

interface Health {
  checked_at: string;
  jobs: { name: string; schedule: string; active: boolean; runs: { at: string; status: string; message: string | null }[] }[];
  sources: { src: string; last_at: string; last_state: string; last_reason: string | null; last_n: number | null; last_published: string | null; failures_7d: number }[];
  days: { total: number; by_state: Record<string, number>; with_errors: number; overdue: number; last_read: string | null };
  national: { edition: number; week: string; entries: number; read_at: string | null } | null;
  stats: { refreshed_at: string; matches: number } | null;
  rankings: { as_of: string; compared_to: string | null } | null;
}
const SOURCES: Record<string, string> = { bc: 'Classement Badminton Canada', qc: 'Classement ABC (Québec)', ca: 'Calendrier Badminton Canada', ts: 'Tournois à venir (tournamentsoftware)' };
const HOURS = 3600 * 1000;

function age(v?: string | null): number { return v ? (Date.now() - new Date(v).getTime()) / HOURS : Infinity; }

export function Collection() {
  const h = useLoad(() => rpc<Health>('bcr_admin_collection_health_v1'), []);
  const d = h.data;
  return (
    <Page title="Santé de la collecte" intro="Tâches planifiées et dernières lectures des sources. Un appel réussi n'implique pas que toutes les pages ont été lues." actions={<button onClick={h.reload}>Actualiser</button>}>
      <Loading loading={h.loading} error={h.error} onRetry={h.reload} />
      {d && (
        <div className="stack">
          <h2>Tâches planifiées</h2>
          {d.jobs.length === 0 && <Empty>Aucune tâche bcr-* planifiée.</Empty>}
          {d.jobs.map((j) => {
            const last = j.runs[0];
            return (
              <div key={j.name} className="card">
                <div className="row"><b>{j.name}</b> <span className="muted small">{j.schedule} (UTC)</span>
                  {!j.active ? <Badge tone="warn">Désactivée</Badge> : !last ? <Badge tone="warn">Jamais exécutée</Badge> : last.status === 'succeeded' ? <Badge tone="ok">Réussie {dateTime(last.at)}</Badge> : <Badge tone="danger">{last.status} {dateTime(last.at)}</Badge>}</div>
                {last?.message && last.status !== 'succeeded' && <p className="small muted">{last.message}</p>}
              </div>
            );
          })}
          <h2>Sources</h2>
          <table><thead><tr><th>Source</th><th>Dernière lecture</th><th>État</th><th>Lignes</th><th>Refus (7 j)</th></tr></thead><tbody>
            {d.sources.map((s) => (
              <tr key={s.src}>
                <td>{SOURCES[s.src] ?? s.src}</td>
                <td>{dateTime(s.last_at)} {age(s.last_published) > 26 && <Badge tone="warn">plus de 26 h sans publication</Badge>}</td>
                <td>{s.last_state === 'rejected' ? <Badge tone="danger">Refusée</Badge> : s.last_state === 'published' ? <Badge tone="ok">Publiée</Badge> : <Badge>{s.last_state}</Badge>}{s.last_reason && <div className="small muted">{s.last_reason}</div>}</td>
                <td>{s.last_n ?? '—'}</td><td>{s.failures_7d}</td>
              </tr>
            ))}
          </tbody></table>
          <div className="grid2">
            <div className="stat"><span className="muted small">Journées de tournoi suivies</span><b>{d.days.total}</b>
              <span className="muted small">{Object.entries(d.days.by_state).map(([k, n]) => `${n} ${k}`).join(' · ')} · dernière lecture {dateTime(d.days.last_read)}</span></div>
            <div className="stat"><span className="muted small">Journées en erreur / en retard</span><b>{d.days.with_errors} / {d.days.overdue}</b></div>
            <div className="stat"><span className="muted small">Classement national</span><b>{d.national ? `Sem. ${d.national.week}` : '—'}</b>
              <span className="muted small">{d.national ? `${d.national.entries} entrées · lu le ${dateTime(d.national.read_at)}` : 'Jamais collecté'}</span></div>
            <div className="stat"><span className="muted small">Statistiques et cotes</span><b>{d.stats ? dateTime(d.stats.refreshed_at) : '—'}</b>
              <span className="muted small">{d.stats ? `${d.stats.matches} matchs` : ''}{d.rankings ? ` · classements au ${day(d.rankings.as_of)}` : ''}</span></div>
          </div>
          <p className="small muted">Vérifié le {dateTime(d.checked_at)}.</p>
        </div>
      )}
    </Page>
  );
}
