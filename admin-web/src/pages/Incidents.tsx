import { rpc } from '../lib/api';
import { dateTime } from '../lib/format';
import { duration, isolated, monitorProblems, type Incident, type Incidents as Data } from '../lib/incidents';
import { Badge, Empty, Loading, Notice, Page, useAction, useLoad } from '../components/ui';

function Item({ i }: { i: Incident }) {
  const open = !i.closed_at;
  return (
    <details className="card incident" open={open}>
      <summary>
        <b>{i.title}</b>{' '}
        {i.scope === 'test' ? <Badge>Essai</Badge> : i.severity === 'critical' ? <Badge tone="danger">Importante</Badge> : <Badge tone="warn">Avertissement</Badge>}{' '}
        {open ? <Badge tone="danger">En cours depuis {duration(i.opened_at, Date.now())}</Badge> : <Badge tone="ok">Réglée en {duration(i.opened_at, i.closed_at!)}</Badge>}
        <span className="muted small"> {dateTime(i.opened_at)}</span>
      </summary>
      <p><b>Conséquence.</b> {i.impact}</p>
      <p><b>Quoi faire.</b> {i.action}</p>
      <table><tbody>
        <tr><th>Début</th><td>{dateTime(i.opened_at)}</td></tr>
        {i.closed_at && <tr><th>Fin</th><td>{dateTime(i.closed_at)}</td></tr>}
        {i.occurrences > 1 && <tr><th>{i.scope === 'app' ? 'Nombre d\'erreurs' : 'Contrôles en panne'}</th><td>{i.occurrences}</td></tr>}
        {i.details.map(([k, v], n) => <tr key={n}><th>{k}</th><td className="detail">{v}</td></tr>)}
        <tr><th>Courriel</th><td>{i.mailed_at ? `Envoyé ${dateTime(i.mailed_at)}` : isolated(i) ? 'Aucun : erreur isolée' : 'Pas encore envoyé'}</td></tr>
        <tr><th>Numéro</th><td>{i.id}</td></tr>
      </tbody></table>
    </details>
  );
}

export function Incidents() {
  const l = useLoad(() => rpc<Data>('bcr_admin_incidents_v1', { p_limit: 100 }), []);
  const a = useAction();
  const d = l.data;
  const open = d?.items.filter((i) => !i.closed_at) ?? [];
  const past = d?.items.filter((i) => i.closed_at) ?? [];
  const test = async () => {
    if (await a.run('test', () => rpc('bcr_admin_incident_test_v1'), 'Essai créé. Le courriel part au prochain contrôle, dans 5 minutes au plus.')) await l.reload();
  };
  return (
    <Page title="Pannes" intro="Le serveur se contrôle toutes les 5 minutes. Chaque panne reste ici avec ses détails, et un courriel part au début et à la fin, sauf pour une erreur isolée de l'app."
      actions={<><button onClick={test} disabled={a.busy !== null}>Envoyer un essai</button><button onClick={l.reload}>Actualiser</button></>}>
      <Notice notice={a.notice} />
      <Loading loading={l.loading && !d} error={l.error} onRetry={l.reload} />
      {d && (
        <div className="stack">
          {monitorProblems(d.monitor).map((t) => <div key={t} className="notice error" role="alert">{t}</div>)}
          <h2>En cours</h2>
          {open.length === 0 && <Empty>{d.monitor.late || !d.monitor.enabled ? 'Aucune panne connue.' : 'Aucune panne en cours.'}</Empty>}
          {open.map((i) => <Item key={i.id} i={i} />)}
          <h2>Historique</h2>
          {past.length === 0 && <Empty>Aucune panne enregistrée.</Empty>}
          {past.map((i) => <Item key={i.id} i={i} />)}
          <p className="small muted">Dernier contrôle : {dateTime(d.monitor.checked_at)}. Alertes envoyées à {d.monitor.mail_to ?? 'personne'}.</p>
        </div>
      )}
    </Page>
  );
}
