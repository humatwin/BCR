import { useState } from 'react';
import { rpc } from '../lib/api';
import { dateTime } from '../lib/format';
import { Empty, Loading, Page, useLoad } from '../components/ui';

interface Entry { at: string; area: string; action: string; target: string; label: string | null; actor: string | null; actor_email: string | null }
const AREAS: Record<string, string> = {
  announcement: 'Annonce', highlight: 'Vidéo', profile: 'Fiche', account: 'Compte', match_report: 'Signalement',
  takedown: 'Photo', rating_event: 'Tournoi (cote)', ranking_gender: 'Sexe (classement)', discipline: 'Tableau',
};

export function AdminLog() {
  const [before, setBefore] = useState<string[]>([]);
  const cursor = before[before.length - 1] ?? null;
  const log = useLoad(() => rpc<{ items: Entry[]; next: string | null }>('bcr_admin_activity_v1', { p_limit: 50, p_before: cursor }), [cursor]);
  return (
    <Page title="Journal des actions" intro="Toutes les décisions prises par un administrateur, du plus récent au plus ancien. Les réglages sportifs ne gardent que leur dernière décision.">
      <Loading loading={log.loading} error={log.error} onRetry={log.reload} />
      {log.data && log.data.items.length === 0 && <Empty>Aucune action.</Empty>}
      {log.data && log.data.items.length > 0 && (
        <table><thead><tr><th>Date</th><th>Par</th><th>Domaine</th><th>Action</th><th>Sur</th></tr></thead><tbody>
          {log.data.items.map((e, i) => (
            <tr key={`${e.at}-${i}`}><td className="small">{dateTime(e.at)}</td><td className="small">{e.actor_email ?? 'SQL / système'}</td>
              <td>{AREAS[e.area] ?? e.area}</td><td>{e.action}</td><td className="small">{e.label ?? e.target}</td></tr>
          ))}
        </tbody></table>
      )}
      <div className="row pager">
        {before.length > 0 && <button onClick={() => setBefore(before.slice(0, -1))}>Plus récent</button>}
        {log.data?.next && <button onClick={() => setBefore([...before, log.data!.next!])}>Plus ancien</button>}
      </div>
    </Page>
  );
}
