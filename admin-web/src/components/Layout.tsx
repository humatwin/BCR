import { useEffect, useState } from 'react';
import { NavLink, Outlet, useLocation } from 'react-router-dom';
import { useAdmin } from '../auth/AuthGate';
import { rpc } from '../lib/api';
import type { Incidents } from '../lib/incidents';
import { config } from '../lib/supabase';

export const SECTIONS: [string, string][] = [
  ['/', 'Tableau de bord'],
  ['/pannes', 'Pannes'],
  ['/videos', 'Courtes vidéos'],
  ['/live', 'Live YouTube'],
  ['/annonces', 'Annonces'],
  ['/journal', 'Journal BCR'],
  ['/fiches', 'Fiches et usurpation'],
  ['/signalements', 'Signalements de match'],
  ['/photos', 'Photos'],
  ['/comptes', 'Comptes'],
  ['/reglages', 'Réglages sportifs'],
  ['/collecte', 'Santé de la collecte'],
  ['/historique', 'Journal des actions'],
];

// Nombre de pannes en cours, relu toutes les 2 minutes et à chaque changement de page. « ! » : surveillance muette.
function useAlert(path: string): string | null {
  const [alert, setAlert] = useState<string | null>(null);
  useEffect(() => {
    let live = true;
    const read = () =>
      rpc<Incidents>('bcr_admin_incidents_v1', { p_limit: 1 })
        .then((d) => { if (live) setAlert(d.open > 0 ? String(d.open) : d.monitor.late ? '!' : null); })
        .catch(() => undefined); // la page Pannes affiche l'erreur elle-même
    void read();
    const timer = setInterval(read, 120000);
    return () => { live = false; clearInterval(timer); };
  }, [path]);
  return alert;
}

export function Layout() {
  const { email, signOut } = useAdmin();
  const alert = useAlert(useLocation().pathname);
  return (
    <div className="shell">
      <nav className="side" aria-label="Sections">
        <div className="brand"><span className="logo">BCR</span> Admin</div>
        <div className="env">{config.environment}</div>
        {SECTIONS.map(([to, label]) => (
          <NavLink key={to} to={to} end={to === '/'} className={({ isActive }) => (isActive ? 'nav active' : 'nav')}>
            {label}{to === '/pannes' && alert && <span className="count" title="Pannes en cours">{alert}</span>}
          </NavLink>
        ))}
        <div className="who">
          <span className="small muted">{email}</span>
          <button onClick={signOut}>Me déconnecter</button>
        </div>
      </nav>
      <main className="content">
        <Outlet />
      </main>
    </div>
  );
}
