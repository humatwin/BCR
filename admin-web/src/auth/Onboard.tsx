import { useState, type FormEvent } from 'react';
import { rpc } from '../lib/api';
import { errorText } from '../components/ui';

const PROVINCES: [string, string][] = [
  ['QC', 'Québec'], ['ON', 'Ontario'], ['NB', 'Nouveau-Brunswick'], ['NS', 'Nouvelle-Écosse'], ['PE', 'Île-du-Prince-Édouard'],
  ['NL', 'Terre-Neuve-et-Labrador'], ['MB', 'Manitoba'], ['SK', 'Saskatchewan'], ['AB', 'Alberta'], ['BC', 'Colombie-Britannique'],
  ['YT', 'Yukon'], ['NT', 'Territoires du Nord-Ouest'], ['NU', 'Nunavut'],
];

// Inscription BCR d'un compte créé hors de l'app, sans rôle : le rôle admin ne se donne qu'en base, à un compte majeur.
export function Onboard({ onDone, onCancel }: { onDone: () => void; onCancel: () => void }) {
  const [age, setAge] = useState('');
  const [province, setProvince] = useState('QC');
  const [understood, setUnderstood] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  async function submit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError('');
    try {
      await rpc('bcr_onboard_v1', { p_roles: [], p_locale: 'fr', p_age: Number(age), p_province: province, p_understood: understood });
      onDone();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  }
  return (
    <form onSubmit={submit} className="stack">
      <h2>Terminer ton inscription</h2>
      <p>Ce compte n’a pas encore de profil BCR. L’âge exact et la province ne sont pas conservés.</p>
      <label>Âge<input type="number" min={14} max={120} step={1} required value={age} onChange={(e) => setAge(e.target.value)} /></label>
      <label>Province ou territoire
        <select value={province} onChange={(e) => setProvince(e.target.value)}>
          {PROVINCES.map(([code, name]) => <option key={code} value={code}>{name}</option>)}
        </select>
      </label>
      <label className="check"><input type="checkbox" required checked={understood} onChange={(e) => setUnderstood(e.target.checked)} />
        J’ai compris : la fiche sportive et les résultats sont publics, le courriel reste privé.</label>
      {error && <div className="notice error" role="alert">{error}</div>}
      <div className="row">
        <button className="primary" disabled={busy}>{busy ? 'Un instant…' : 'Continuer'}</button>
        <button type="button" onClick={onCancel}>Me déconnecter</button>
      </div>
    </form>
  );
}
