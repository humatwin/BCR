import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom';
import { AuthGate } from './auth/AuthGate';
import { Layout } from './components/Layout';
import { Dashboard } from './pages/Dashboard';
import { Incidents } from './pages/Incidents';
import { Videos } from './pages/Videos';
import { Live } from './pages/Live';
import { Announcements } from './pages/Announcements';
import { Journal } from './pages/Journal';
import { Profiles } from './pages/Profiles';
import { MatchReports } from './pages/MatchReports';
import { Photos } from './pages/Photos';
import { Accounts } from './pages/Accounts';
import { Sports } from './pages/Sports';
import { Collection } from './pages/Collection';
import { AdminLog } from './pages/AdminLog';

export function App() {
  return (
    <AuthGate>
      <BrowserRouter>
        <Routes>
          <Route element={<Layout />}>
            <Route index element={<Dashboard />} />
            <Route path="pannes" element={<Incidents />} />
            <Route path="videos" element={<Videos />} />
            <Route path="live" element={<Live />} />
            <Route path="annonces" element={<Announcements />} />
            <Route path="journal" element={<Journal />} />
            <Route path="fiches" element={<Profiles />} />
            <Route path="signalements" element={<MatchReports />} />
            <Route path="photos" element={<Photos />} />
            <Route path="comptes" element={<Accounts />} />
            <Route path="reglages" element={<Sports />} />
            <Route path="collecte" element={<Collection />} />
            <Route path="historique" element={<AdminLog />} />
            <Route path="*" element={<Navigate to="/" replace />} />
          </Route>
        </Routes>
      </BrowserRouter>
    </AuthGate>
  );
}
