import { useEffect, useState } from 'react';
import { rpc, type EventItem, type MatchItem } from '../lib/api';
import { day } from '../lib/format';
import { errorText } from './ui';

function useDebounced<T>(value: T, ms = 300) {
  const [v, setV] = useState(value);
  useEffect(() => {
    const t = setTimeout(() => setV(value), ms);
    return () => clearTimeout(t);
  }, [value, ms]);
  return v;
}

export function EventPicker({ value, onChange }: { value: EventItem | null; onChange: (e: EventItem | null) => void }) {
  const [query, setQuery] = useState('');
  const q = useDebounced(query.trim());
  const [items, setItems] = useState<EventItem[]>([]);
  const [error, setError] = useState('');
  useEffect(() => {
    let live = true;
    if (value || q.length < 2) {
      setItems([]);
      return;
    }
    rpc<{ items: EventItem[] }>('bcr_find_events_v1', { p_query: q, p_limit: 8, p_offset: 0 })
      .then((r) => live && (setItems(r.items), setError('')))
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, [q, value]);
  if (value)
    return (
      <div className="row">
        <span><b>{value.title}</b> <span className="muted small">{day(value.starts_on)}</span></span>
        <button type="button" className="link" onClick={() => onChange(null)}>Changer</button>
      </div>
    );
  return (
    <div className="stack">
      <input placeholder="Chercher un tournoi (2 lettres minimum)" value={query} onChange={(e) => setQuery(e.target.value)} />
      {error && <span className="small" role="alert">{error}</span>}
      {items.map((ev) => (
        <button type="button" key={ev.id} className="option" onClick={() => onChange(ev)}>
          {ev.title} <span className="muted small">{day(ev.starts_on)} au {day(ev.ends_on)}</span>
        </button>
      ))}
    </div>
  );
}

export function matchLabel(m: MatchItem): string {
  const side = (s: 'A' | 'B') => m.players.filter((p) => p.side === s).map((p) => p.name).join(' / ');
  return `${m.discipline} · ${side('A')} – ${side('B')}`;
}

export function MatchPicker({ event, value, onChange }: { event: string; value: MatchItem | null; onChange: (m: MatchItem | null) => void }) {
  const [query, setQuery] = useState('');
  const q = useDebounced(query.trim());
  const [items, setItems] = useState<MatchItem[]>([]);
  const [error, setError] = useState('');
  useEffect(() => {
    let live = true;
    if (value || q.length < 2) {
      setItems([]);
      return;
    }
    rpc<{ items: MatchItem[] }>('bcr_event_matches_v2', { p_event: event, p_query: q, p_limit: 10, p_offset: 0 })
      .then((r) => live && (setItems(r.items), setError('')))
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, [q, event, value]);
  if (value)
    return (
      <div className="row">
        <span>{matchLabel(value)} <span className="muted small">{day(value.day)}</span></span>
        <button type="button" className="link" onClick={() => onChange(null)}>Retirer</button>
      </div>
    );
  return (
    <div className="stack">
      <input placeholder="Nom d'un joueur du match (facultatif)" value={query} onChange={(e) => setQuery(e.target.value)} />
      {error && <span className="small" role="alert">{error}</span>}
      {items.map((m) => (
        <button type="button" key={m.day + m.match} className="option" onClick={() => onChange(m)}>
          {matchLabel(m)} <span className="muted small">{day(m.day)}</span>
        </button>
      ))}
    </div>
  );
}
