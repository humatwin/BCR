import { createContext, useCallback, useContext, useEffect, useState, type FormEvent, type ReactNode } from 'react';
import { supabase } from '../lib/supabase';
import { errorText } from '../components/ui';
import { Onboard } from './Onboard';
import { Recover } from './Recover';
import { decideGate, type GateState } from './state';

interface AdminSession {
  email: string;
  signOut: () => Promise<void>;
}
const Ctx = createContext<AdminSession | null>(null);
export const useAdmin = () => useContext(Ctx)!;

const IDLE_MS = 30 * 60 * 1000; // déconnexion après 30 minutes sans activité

async function readGate(): Promise<{ state: GateState; email: string }> {
  const { data } = await supabase.auth.getSession();
  const session = data.session;
  if (!session) return { state: 'signed_out', email: '' };
  const [aal, me] = await Promise.all([
    supabase.auth.mfa.getAuthenticatorAssuranceLevel(),
    supabase.rpc('bcr_admin_session_v1'),
  ]);
  const r = (me.data ?? {}) as { ok?: boolean; admin?: boolean; active?: boolean };
  const valid = !me.error && r.ok === true;
  const profile = valid && r.admin !== true ? await supabase.rpc('bcr_me_v1') : null;
  const state = decideGate({
    hasSession: true,
    sessionValid: valid,
    admin: r.admin === true,
    onboarding: (profile?.data as { state?: string } | null)?.state === 'onboarding',
    active: r.active === true,
    currentLevel: aal.data?.currentLevel ?? null,
    nextLevel: aal.data?.nextLevel ?? null,
  });
  return { state, email: session.user.email ?? '' };
}

export function AuthGate({ children }: { children: ReactNode }) {
  const [gate, setGate] = useState<{ state: GateState | 'loading'; email: string }>({ state: 'loading', email: '' });
  const refresh = useCallback(async () => {
    try {
      setGate(await readGate());
    } catch {
      setGate({ state: 'signed_out', email: '' });
    }
  }, []);
  const signOut = useCallback(async () => {
    await supabase.auth.signOut();
    setGate({ state: 'signed_out', email: '' });
  }, []);

  useEffect(() => {
    void refresh();
    const { data } = supabase.auth.onAuthStateChange((event) => {
      if (event === 'SIGNED_OUT') setGate({ state: 'signed_out', email: '' });
    });
    return () => data.subscription.unsubscribe();
  }, [refresh]);

  // Déconnexion automatique après inactivité.
  useEffect(() => {
    if (gate.state !== 'ready') return;
    let timer = window.setTimeout(signOut, IDLE_MS);
    const bump = () => {
      window.clearTimeout(timer);
      timer = window.setTimeout(signOut, IDLE_MS);
    };
    const events = ['mousedown', 'keydown', 'touchstart', 'scroll'];
    events.forEach((e) => window.addEventListener(e, bump, { passive: true }));
    return () => {
      window.clearTimeout(timer);
      events.forEach((e) => window.removeEventListener(e, bump));
    };
  }, [gate.state, signOut]);

  if (gate.state === 'loading') return <Shell><p className="muted">Vérification de la session…</p></Shell>;
  if (gate.state === 'signed_out') return <Shell><SignIn onDone={refresh} /></Shell>;
  if (gate.state === 'onboarding') return <Shell><Onboard onDone={refresh} onCancel={signOut} /></Shell>;
  if (gate.state === 'not_admin' || gate.state === 'suspended')
    return (
      <Shell>
        <h2>Accès refusé</h2>
        <p>
          {gate.state === 'suspended'
            ? 'Cette session n’est plus valide (compte suspendu, non confirmé ou session expirée).'
            : 'Ce compte n’est pas administrateur de BCR.'}
        </p>
        <button onClick={signOut}>Me déconnecter</button>
      </Shell>
    );
  if (gate.state === 'enroll') return <Shell><Enroll onDone={refresh} onCancel={signOut} /></Shell>;
  if (gate.state === 'challenge') return <Shell><Challenge onDone={refresh} onCancel={signOut} /></Shell>;
  return <Ctx.Provider value={{ email: gate.email, signOut }}>{children}</Ctx.Provider>;
}

function Shell({ children }: { children: ReactNode }) {
  return (
    <main className="auth">
      <div className="auth-card">
        <div className="brand"><span className="logo">BCR</span> Administration</div>
        {children}
      </div>
    </main>
  );
}

function SignIn({ onDone }: { onDone: () => void }) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [recovering, setRecovering] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  async function submit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError('');
    const { error: err } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
    setBusy(false);
    if (err) setError('Courriel ou mot de passe incorrect, ou courriel non confirmé.');
    else onDone();
  }
  if (recovering) return <Recover email={email} onDone={onDone} onCancel={() => setRecovering(false)} />;
  return (
    <form onSubmit={submit} className="stack">
      <h2>Connexion</h2>
      <label>Courriel<input type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} /></label>
      <label>Mot de passe<input type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} /></label>
      {error && <div className="notice error" role="alert">{error}</div>}
      <button className="primary" disabled={busy}>{busy ? 'Connexion…' : 'Me connecter'}</button>
      <button type="button" onClick={() => setRecovering(true)}>Mot de passe oublié</button>
      <p className="muted small">Même compte que dans l’app. Un code à usage unique (2FA) est ensuite demandé.</p>
    </form>
  );
}

function CodeField({ value, onChange }: { value: string; onChange: (v: string) => void }) {
  return (
    <label>
      Code à 6 chiffres
      <input inputMode="numeric" autoComplete="one-time-code" pattern="[0-9]{6}" maxLength={6} required autoFocus
        value={value} onChange={(e) => onChange(e.target.value.replace(/\D/g, ''))} />
    </label>
  );
}

function Enroll({ onDone, onCancel }: { onDone: () => void; onCancel: () => void }) {
  const [factor, setFactor] = useState<{ id: string; qr: string; secret: string } | null>(null);
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  useEffect(() => {
    let live = true;
    (async () => {
      try {
        // Un essai abandonné laisse un facteur non vérifié : le retirer avant d'en créer un nouveau.
        const list = await supabase.auth.mfa.listFactors();
        for (const f of list.data?.all ?? []) {
          if (f.status !== 'verified') await supabase.auth.mfa.unenroll({ factorId: f.id });
        }
        const { data, error: err } = await supabase.auth.mfa.enroll({ factorType: 'totp', friendlyName: `BCR admin ${Date.now()}` });
        if (err || !data) throw err ?? new Error('Inscription 2FA impossible');
        if (live) setFactor({ id: data.id, qr: data.totp.qr_code, secret: data.totp.secret });
      } catch (e) {
        if (live) setError(errorText(e));
      }
    })();
    return () => {
      live = false;
    };
  }, []);
  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!factor) return;
    setBusy(true);
    setError('');
    const { error: err } = await supabase.auth.mfa.challengeAndVerify({ factorId: factor.id, code });
    setBusy(false);
    if (err) setError('Code refusé. Vérifie l’heure de ton téléphone et réessaie.');
    else onDone();
  }
  return (
    <form onSubmit={submit} className="stack">
      <h2>Activer la double authentification</h2>
      <p>Scanne ce code avec une app d’authentification (Mots de passe d’Apple, Google Authenticator, 1Password…). Cette étape n’a lieu qu’une fois.</p>
      {factor ? (
        <>
          <img className="qr" src={factor.qr} alt="Code QR de la double authentification" width={200} height={200} />
          <details><summary>Saisir la clé à la main</summary><code className="secret">{factor.secret}</code></details>
          <CodeField value={code} onChange={setCode} />
        </>
      ) : (
        !error && <p className="muted">Préparation…</p>
      )}
      {error && <div className="notice error" role="alert">{error}</div>}
      <div className="row">
        <button className="primary" disabled={busy || !factor || code.length !== 6}>{busy ? 'Vérification…' : 'Activer'}</button>
        <button type="button" onClick={onCancel}>Annuler</button>
      </div>
    </form>
  );
}

function Challenge({ onDone, onCancel }: { onDone: () => void; onCancel: () => void }) {
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  async function submit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError('');
    try {
      const list = await supabase.auth.mfa.listFactors();
      const factor = list.data?.totp?.[0];
      if (!factor) throw new Error('Aucun facteur 2FA vérifié.');
      const { error: err } = await supabase.auth.mfa.challengeAndVerify({ factorId: factor.id, code });
      if (err) throw new Error('Code refusé.');
      onDone();
    } catch (e) {
      setError(errorText(e));
    } finally {
      setBusy(false);
    }
  }
  return (
    <form onSubmit={submit} className="stack">
      <h2>Code de vérification</h2>
      <p>Entre le code affiché par ton app d’authentification.</p>
      <CodeField value={code} onChange={setCode} />
      {error && <div className="notice error" role="alert">{error}</div>}
      <div className="row">
        <button className="primary" disabled={busy || code.length !== 6}>{busy ? 'Vérification…' : 'Valider'}</button>
        <button type="button" onClick={onCancel}>Me déconnecter</button>
      </div>
    </form>
  );
}
