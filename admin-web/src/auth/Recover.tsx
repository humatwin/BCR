import { useState, type FormEvent } from 'react';
import { supabase } from '../lib/supabase';

const MIN_PASSWORD = 8; // même règle que l'app

// Mot de passe oublié : code reçu par courriel, puis nouveau mot de passe. La 2FA reste demandée ensuite.
export function Recover({ email: initial, onDone, onCancel }: { email: string; onDone: () => void; onCancel: () => void }) {
  const [email, setEmail] = useState(initial);
  const [step, setStep] = useState<'email' | 'code' | 'password'>('email');
  const [code, setCode] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  async function submit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError('');
    try {
      const failure = await (step === 'email' ? send() : change());
      if (failure) setError(failure);
    } catch {
      setError('Réseau indisponible. Réessaie.');
    } finally {
      setBusy(false);
    }
  }

  async function send(): Promise<string | null> {
    const { error: err } = await supabase.auth.resetPasswordForEmail(email.trim());
    if (err) return err.status === 429 ? 'Trop de demandes. Attends une minute et réessaie.' : 'Envoi impossible. Réessaie.';
    setStep('code');
    return null;
  }

  async function change(): Promise<string | null> {
    // Le code ne sert qu'une fois : s'il a déjà été accepté, seul le mot de passe est à refaire.
    if (step === 'code') {
      const { error: err } = await supabase.auth.verifyOtp({ email: email.trim(), token: code, type: 'recovery' });
      if (err) return err.status === 429 ? 'Trop d’essais. Attends une minute et réessaie.' : 'Code refusé ou expiré. Vérifie-le ou demande un nouveau code.';
      setStep('password');
    }
    const { error: err } = await supabase.auth.updateUser({ password });
    if (err && err.code !== 'same_password') {
      if (err.code === 'insufficient_aal') return 'La 2FA est déjà active sur ce compte : recharge la page et entre ton code 2FA.';
      return err.code === 'weak_password' ? 'Mot de passe trop faible. Choisis-en un plus long.' : 'Mot de passe non enregistré. Réessaie.';
    }
    onDone();
    return null;
  }

  // Après le code, une session est ouverte : la fermer en cas d'abandon.
  async function cancel() {
    if (step === 'password') await supabase.auth.signOut();
    onCancel();
  }

  return (
    <form onSubmit={submit} className="stack">
      <h2>Mot de passe oublié</h2>
      {step === 'email' ? (
        <label>Courriel<input type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} /></label>
      ) : (
        <>
          {step === 'code' ? (
            <>
              <p>Si un compte existe pour {email.trim()}, un code vient d’y être envoyé.</p>
              <label>Code reçu par courriel
                <input inputMode="numeric" autoComplete="one-time-code" pattern="[0-9]{6,10}" maxLength={10} required autoFocus
                  value={code} onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))} />
              </label>
            </>
          ) : (
            <p>Code accepté. Choisis ton nouveau mot de passe.</p>
          )}
          <label>Nouveau mot de passe ({MIN_PASSWORD} caractères au moins)
            <input type="password" autoComplete="new-password" minLength={MIN_PASSWORD} maxLength={72} required value={password} onChange={(e) => setPassword(e.target.value)} />
          </label>
        </>
      )}
      {error && <div className="notice error" role="alert">{error}</div>}
      <div className="row">
        <button className="primary" disabled={busy}>{busy ? 'Un instant…' : step === 'email' ? 'Envoyer le code' : 'Enregistrer'}</button>
        {step === 'code' && <button type="button" disabled={busy} onClick={() => { setCode(''); setError(''); setStep('email'); }}>Demander un autre code</button>}
        <button type="button" disabled={busy} onClick={() => void cancel()}>Annuler</button>
      </div>
    </form>
  );
}
