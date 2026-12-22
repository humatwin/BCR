import { NavLink, Outlet } from 'react-router-dom';
import { useAdmin } from '../auth/AuthGate';
import { config } from '../lib/supabase';

export const SECTIONS: [string, string][] = [
  ['/', 'Tableau de bord'],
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

export function Layout() {
  const { email, signOut } = useAdmin();
  return (
    <div className="shell">
      <nav className="side" aria-label="Sections">
        <div className="brand"><span className="logo">BCR</span> Admin</div>
        <div className="env">{config.environment}</div>
        {SECTIONS.map(([to, label]) => (
          <NavLink key={to} to={to} end={to === '/'} className={({ isActive }) => (isActive ? 'nav active' : 'nav')}>
            {label}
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
