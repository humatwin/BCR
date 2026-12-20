import { useCallback, useEffect, useRef, useState, type ReactNode } from 'react';
import { BcrError } from '../lib/rpc';

export function errorText(e: unknown): string {
  if (e instanceof BcrError) return e.message;
  if (e instanceof Error) return e.message;
  return 'Erreur inattendue.';
}

// Charge des données et recharge à la demande ; ignore une réponse arrivée après un changement de paramètres.
export function useLoad<T>(load: () => Promise<T>, deps: unknown[]) {
  const [state, setState] = useState<{ data?: T; error?: string; loading: boolean }>({ loading: true });
  const seq = useRef(0);
  // eslint-disable-next-line react-hooks/exhaustive-deps
  const run = useCallback(load, deps);
  const reload = useCallback(async () => {
    const n = ++seq.current;
    setState((s) => ({ ...s, loading: true, error: undefined }));
    try {
      const data = await run();
      if (n === seq.current) setState({ data, loading: false });
    } catch (e) {
      if (n === seq.current) setState({ error: errorText(e), loading: false });
    }
  }, [run]);
  useEffect(() => {
    void reload();
  }, [reload]);
  return { ...state, reload };
}

// Action avec état « en cours » et message de retour. Le bouton reste désactivé pendant sa propre requête.
export function useAction() {
  const [busy, setBusy] = useState<string | null>(null);
  const [notice, setNotice] = useState<{ kind: 'ok' | 'error'; text: string } | null>(null);
  const run = useCallback(async (key: string, fn: () => Promise<unknown>, success?: string) => {
    setBusy(key);
    setNotice(null);
    try {
      await fn();
      if (success) setNotice({ kind: 'ok', text: success });
      return true;
    } catch (e) {
      setNotice({ kind: 'error', text: errorText(e) });
      return false;
    } finally {
      setBusy(null);
    }
  }, []);
  return { busy, notice, run, setNotice };
}

export function Notice({ notice }: { notice: { kind: 'ok' | 'error'; text: string } | null }) {
  if (!notice) return null;
  return <div className={`notice ${notice.kind}`} role={notice.kind === 'error' ? 'alert' : 'status'}>{notice.text}</div>;
}

export function Loading({ loading, error, onRetry }: { loading: boolean; error?: string; onRetry?: () => void }) {
  if (error)
    return (
      <div className="notice error" role="alert">
        {error} {onRetry && <button className="link" onClick={onRetry}>Réessayer</button>}
      </div>
    );
  if (loading) return <p className="muted">Chargement…</p>;
  return null;
}

export function Empty({ children }: { children: ReactNode }) {
  return <p className="empty">{children}</p>;
}

export function Page({ title, intro, actions, children }: { title: string; intro?: ReactNode; actions?: ReactNode; children: ReactNode }) {
  return (
    <section className="page">
      <header className="page-head">
        <div>
          <h1>{title}</h1>
          {intro && <p className="muted">{intro}</p>}
        </div>
        {actions && <div className="row">{actions}</div>}
      </header>
      {children}
    </section>
  );
}

export function Tabs<T extends string>({ value, options, onChange }: { value: T; options: [T, string][]; onChange: (v: T) => void }) {
  return (
    <div className="tabs" role="tablist">
      {options.map(([v, label]) => (
        <button key={v} role="tab" aria-selected={v === value} className={v === value ? 'tab active' : 'tab'} onClick={() => onChange(v)}>
          {label}
        </button>
      ))}
    </div>
  );
}

export function Pager({ offset, limit, count, onChange }: { offset: number; limit: number; count: number; onChange: (o: number) => void }) {
  if (offset === 0 && count < limit) return null;
  return (
    <div className="row pager">
      <button disabled={offset === 0} onClick={() => onChange(Math.max(0, offset - limit))}>Précédent</button>
      <span className="muted">{offset + 1} à {offset + count}</span>
      <button disabled={count < limit} onClick={() => onChange(offset + limit)}>Suivant</button>
    </div>
  );
}

export function Badge({ tone = 'neutral', children }: { tone?: 'neutral' | 'ok' | 'warn' | 'danger'; children: ReactNode }) {
  return <span className={`badge ${tone}`}>{children}</span>;
}
