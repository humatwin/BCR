import { useState } from 'react';
import { rpc } from '../lib/api';
import { day, pct } from '../lib/format';
import { Loading, Page, Tabs, useLoad } from '../components/ui';

interface Activity { guest_open: number; member_open: number; guest_engaged: number; member_engaged: number }
interface Metrics {
  accounts: number; through: string; roles: Record<string, number>; signups: Record<string, number>;
  activity: Record<string, Activity>; profiles: { claimed: number; eligible: number; claimed_pct: number | null };
  provinces: Record<string, number>; guest_cohort: { visitors: number; converted: number; conversion_pct: number | null };
  features: { feature?: string; name?: string; events?: number; count?: number }[]; paid_subscribers: number | null;
}
interface GrowthDay { day: string; signups: number; converted: number; guest_open: number; member_open: number; member_engaged: number }
interface Cohort { day: string; signups: number; returns: Record<string, { open_pct: number; engaged_pct: number } | null> }

function Stat({ label, value, hint }: { label: string; value: string | number; hint?: string }) {
  return <div className="stat"><span className="muted small">{label}</span><b>{value}</b>{hint && <span className="muted small">{hint}</span>}</div>;
}

export function Dashboard() {
  const [days, setDays] = useState<'7' | '30' | '90'>('30');
  const metrics = useLoad(() => rpc<Metrics>('bcr_admin_metrics_v1', { p_days: 30, p_limit: 10, p_offset: 0 }), []);
  const growth = useLoad(() => rpc<{ days: GrowthDay[] }>('bcr_admin_growth_v1', { p_days: Number(days), p_end: null }), [days]);
  const retention = useLoad(() => rpc<{ cohorts: Cohort[] }>('bcr_admin_retention_v1', { p_days: Number(days), p_end: null }), [days]);
  const m = metrics.data;
  const sum = (k: keyof GrowthDay) => (growth.data?.days ?? []).reduce((s, d) => s + Number(d[k] ?? 0), 0);
  return (
    <Page title="Tableau de bord" intro={m ? `Données arrêtées au ${day(m.through)}. La mesure d’usage ne compte que les appareils qui y ont consenti.` : undefined}>
      <Loading loading={metrics.loading} error={metrics.error} onRetry={metrics.reload} />
      {m && (
        <div className="grid2">
          <Stat label="Comptes" value={m.accounts} hint={`${m.signups['7'] ?? 0} nouveaux en 7 jours`} />
          <Stat label="Fiches associées" value={m.profiles.claimed} hint={`${pct(m.profiles.claimed_pct)} des ${m.profiles.eligible} fiches`} />
          <Stat label="Ouvertures (7 jours)" value={(m.activity['7']?.member_open ?? 0) + (m.activity['7']?.guest_open ?? 0)} hint={`${m.activity['7']?.member_open ?? 0} membres · ${m.activity['7']?.guest_open ?? 0} invités`} />
          <Stat label="Invités devenus membres" value={m.guest_cohort.converted} hint={`${pct(m.guest_cohort.conversion_pct)} de ${m.guest_cohort.visitors}`} />
          <Stat label="Abonnés payants" value={m.paid_subscribers ?? '—'} hint={m.paid_subscribers == null ? 'Pas encore mesuré' : undefined} />
          <Stat label="Rôles" value={Object.entries(m.roles).map(([r, n]) => `${n} ${r}`).join(' · ') || '—'} />
        </div>
      )}
      <h2 style={{ marginTop: '1.5rem' }}>Croissance et rétention</h2>
      <Tabs value={days} onChange={setDays} options={[['7', '7 jours'], ['30', '30 jours'], ['90', '90 jours']]} />
      <Loading loading={growth.loading} error={growth.error} onRetry={growth.reload} />
      {growth.data && (
        <div className="grid2">
          <Stat label="Inscriptions" value={sum('signups')} />
          <Stat label="Conversions d’invités" value={sum('converted')} />
          <Stat label="Ouvertures membres" value={sum('member_open')} />
          <Stat label="Membres engagés (jours cumulés)" value={sum('member_engaged')} />
        </div>
      )}
      <Loading loading={retention.loading} error={retention.error} onRetry={retention.reload} />
      {retention.data && retention.data.cohorts.length > 0 && (
        <table style={{ marginTop: '1rem' }}><thead><tr><th>Cohorte</th><th>Inscriptions</th><th>Retour J+1</th><th>J+7</th><th>J+30</th></tr></thead><tbody>
          {retention.data.cohorts.map((c) => (
            <tr key={c.day}><td>{day(c.day)}</td><td>{c.signups}</td>
              {(['1', '7', '30'] as const).map((k) => <td key={k}>{c.returns[k] ? pct(c.returns[k]!.open_pct) : '—'}</td>)}</tr>
          ))}
        </tbody></table>
      )}
    </Page>
  );
}
