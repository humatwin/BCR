import { useState, type FormEvent } from 'react';
import { rpc } from '../lib/api';
import { fresh, matchOver, minus, other, point, youtubeId, type Score, type Side } from '../lib/score';
import { dateTime } from '../lib/format';
import { Board, type LiveData } from '../components/Board';
import { Badge, Empty, Loading, Notice, Page, useAction, useLoad } from '../components/ui';

const OVERLAY_URL = `${window.location.origin}/overlay`;
const STATUS: Record<LiveData['status'], [string, 'neutral' | 'ok' | 'warn' | 'danger']> = {
  scheduled: ['Programmé', 'warn'],
  live: ['En direct', 'danger'],
  ended: ['Terminé', 'neutral'],
};

type Fields = Record<string, string | number | boolean | null>;
const scoreOf = (l: LiveData): Score => ({
  score_a: l.score_a, score_b: l.score_b, games_a: l.games_a, games_b: l.games_b, server: l.server,
});

export function Live() {
  const data = useLoad(() => rpc<{ current: LiveData | null; recent: LiveData[] }>('bcr_admin_lives_v1'), []);
  const current = data.data?.current ?? null;
  return (
    <Page
      title="Live YouTube"
      intro="Diffuse avec OBS sur la chaîne YouTube de BCR. Le tableau de score s'ajoute dans OBS comme source navigateur et se met à jour en 1 à 2 secondes. L'app affiche la vidéo du live programmé ou en cours."
    >
      <Loading loading={data.loading && !data.data} error={data.error} onRetry={data.reload} />
      {data.data && (current ? <Control key={current.id} initial={current} onChanged={data.reload} /> : <Create onDone={data.reload} />)}
      <Obs />
      {data.data && (
        <section className="card stack">
          <h2>Lives terminés</h2>
          {data.data.recent.length === 0 ? (
            <Empty>Aucun live terminé.</Empty>
          ) : (
            data.data.recent.map((l) => (
              <div key={l.id} className="row small">
                <strong>{l.title}</strong>
                <span className="muted">{l.player_a} {l.games_a}–{l.games_b} {l.player_b}</span>
                <span className="muted">{l.ended_at ? dateTime(l.ended_at) : ''}</span>
              </div>
            ))
          )}
        </section>
      )}
    </Page>
  );
}

function Create({ onDone }: { onDone: () => void }) {
  const act = useAction();
  const [f, setF] = useState({ title: '', youtube: '', player_a: '', player_b: '' });
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const fields: Fields = { title: f.title, player_a: f.player_a, player_b: f.player_b };
    if (f.youtube.trim()) fields.youtube = f.youtube;
    if (await act.run('create', () => rpc('bcr_admin_live_save_v1', { p_live: null, p_revision: null, p_fields: fields }))) onDone();
  };
  const badLink = f.youtube.trim() !== '' && !youtubeId(f.youtube);
  return (
    <form className="card stack" onSubmit={submit}>
      <h2>Préparer un live</h2>
      <label>Titre (affiché dans l'app)
        <input required maxLength={80} value={f.title} onChange={(e) => setF({ ...f, title: e.target.value })} placeholder="Finale simple messieurs" />
      </label>
      <div className="grid2">
        <label>Joueur ou équipe A
          <input required maxLength={60} value={f.player_a} onChange={(e) => setF({ ...f, player_a: e.target.value })} placeholder="Dupont / Roy" />
        </label>
        <label>Joueur ou équipe B
          <input required maxLength={60} value={f.player_b} onChange={(e) => setF({ ...f, player_b: e.target.value })} placeholder="Tremblay / Côté" />
        </label>
      </div>
      <label>Lien du live YouTube (facultatif, ajoutable plus tard)
        <input value={f.youtube} onChange={(e) => setF({ ...f, youtube: e.target.value })} placeholder="https://youtube.com/live/…" />
      </label>
      {badLink && <div className="notice error">Lien YouTube non reconnu.</div>}
      <Notice notice={act.notice} />
      <div className="row"><button className="primary" disabled={act.busy !== null || badLink}>Créer le live</button></div>
    </form>
  );
}

function Control({ initial, onChanged }: { initial: LiveData; onChanged: () => void }) {
  const [live, setLive] = useState(initial);
  const [history, setHistory] = useState<Score[]>([]);
  const act = useAction();
  const busy = act.busy !== null;

  const save = (key: string, fields: Fields, success?: string) =>
    act.run(key, async () => {
      const r = await rpc<{ live: LiveData }>('bcr_admin_live_save_v1', { p_live: live.id, p_revision: live.revision, p_fields: fields });
      setLive(r.live);
    }, success);

  const setScore = async (key: string, next: Score, remember = true) => {
    const before = scoreOf(live);
    if (await save(key, { ...next })) {
      if (remember) setHistory((h) => [...h.slice(-49), before]);
    }
  };

  const onPoint = async (side: Side) => {
    const { next, gameEnded } = point(scoreOf(live), side);
    await setScore('point-' + side, next);
    if (gameEnded) act.setNotice({ kind: 'ok', text: `Manche pour ${side === 'a' ? live.player_a : live.player_b}.` });
  };
  const undo = async () => {
    const prev = history[history.length - 1];
    if (prev && (await save('undo', { ...prev }))) setHistory((h) => h.slice(0, -1));
  };
  const end = async () => {
    if (!window.confirm('Terminer ce live ? Il disparaîtra de l’app et ne pourra plus être modifié.')) return;
    if (await save('end', { status: 'ended' })) onChanged();
  };
  const done = matchOver(scoreOf(live));
  const [status, tone] = STATUS[live.status];

  return (
    <section className="card stack">
      <div className="row">
        <h2 style={{ margin: 0 }}>{live.title}</h2>
        <Badge tone={tone}>{status}</Badge>
        {live.youtube_id ? (
          <a href={`https://www.youtube.com/watch?v=${live.youtube_id}`} target="_blank" rel="noreferrer noopener">Voir sur YouTube</a>
        ) : (
          <span className="muted small">Aucun lien YouTube : l'app n'affichera pas encore la vidéo.</span>
        )}
      </div>
      <div className="live-preview"><Board live={live} /></div>
      {!live.board && <div className="notice">Tableau masqué dans la vidéo.</div>}
      {done && <div className="notice ok">Match terminé : {done === 'a' ? live.player_a : live.player_b} gagne.</div>}

      <div className="score-pad">
        {(['a', 'b'] as Side[]).map((side) => (
          <div key={side} className="side-box">
            <strong>{side === 'a' ? live.player_a : live.player_b}</strong>
            <div className="big">{side === 'a' ? live.score_a : live.score_b}</div>
            <div className="muted small" style={{ textAlign: 'center' }}>Manches : {side === 'a' ? live.games_a : live.games_b}</div>
            <button className="primary plus" disabled={busy || done !== null} onClick={() => onPoint(side)}>+1 point</button>
            <div className="row">
              <button disabled={busy} onClick={() => setScore('minus-' + side, minus(scoreOf(live), side))}>−1</button>
              <button disabled={busy || live.server === side} onClick={() => setScore('serve-' + side, { ...scoreOf(live), server: side })}>Au service</button>
            </div>
          </div>
        ))}
      </div>

      <div className="row">
        <button disabled={busy || history.length === 0} onClick={undo}>Annuler la dernière action</button>
        <button disabled={busy || !live.server} onClick={() => setScore('swap', { ...scoreOf(live), server: other(live.server!) })}>Changer de serveur</button>
        <button disabled={busy} onClick={() => save('board', { board: !live.board })}>{live.board ? 'Masquer le tableau' : 'Afficher le tableau'}</button>
        <button
          disabled={busy}
          onClick={() => {
            if (window.confirm('Remettre le score à 0-0, manches comprises ?')) void setScore('reset', fresh());
          }}
        >Remettre à zéro</button>
      </div>
      <Notice notice={act.notice} />

      <Settings live={live} busy={busy} save={save} />

      <div className="row">
        {live.status === 'scheduled' && (
          <button className="primary" disabled={busy} onClick={() => save('start', { status: 'live' }, 'Live démarré : il apparaît dans l’app.')}>Démarrer le live</button>
        )}
        <button className="danger" disabled={busy} onClick={end}>Terminer le live</button>
      </div>
    </section>
  );
}

function Settings({ live, busy, save }: { live: LiveData; busy: boolean; save: (k: string, f: Fields, s?: string) => Promise<boolean> }) {
  const [f, setF] = useState({ title: live.title, player_a: live.player_a, player_b: live.player_b, youtube: live.youtube_id ?? '' });
  const badLink = f.youtube.trim() !== '' && !youtubeId(f.youtube);
  const submit = (e: FormEvent) => {
    e.preventDefault();
    void save('settings', { title: f.title, player_a: f.player_a, player_b: f.player_b, youtube: f.youtube.trim() || null }, 'Enregistré.');
  };
  return (
    <details>
      <summary>Modifier les noms, le titre ou le lien YouTube</summary>
      <form className="stack" style={{ marginTop: '.75rem' }} onSubmit={submit}>
        <label>Titre<input required maxLength={80} value={f.title} onChange={(e) => setF({ ...f, title: e.target.value })} /></label>
        <div className="grid2">
          <label>Joueur ou équipe A<input required maxLength={60} value={f.player_a} onChange={(e) => setF({ ...f, player_a: e.target.value })} /></label>
          <label>Joueur ou équipe B<input required maxLength={60} value={f.player_b} onChange={(e) => setF({ ...f, player_b: e.target.value })} /></label>
        </div>
        <label>Lien du live YouTube<input value={f.youtube} onChange={(e) => setF({ ...f, youtube: e.target.value })} placeholder="https://youtube.com/live/…" /></label>
        {badLink && <div className="notice error">Lien YouTube non reconnu.</div>}
        <div className="row"><button className="primary" disabled={busy || badLink}>Enregistrer</button></div>
      </form>
    </details>
  );
}

function Obs() {
  const [copied, setCopied] = useState(false);
  return (
    <section className="card stack">
      <h2>Ajouter le tableau dans OBS</h2>
      <ol className="small" style={{ margin: 0, paddingLeft: '1.2rem', lineHeight: 1.6 }}>
        <li>Dans OBS, scène du live : <strong>+</strong> sous « Sources » › <strong>Navigateur</strong>.</li>
        <li>URL : <code>{OVERLAY_URL}</code>, largeur 1920, hauteur 1080.</li>
        <li>Place cette source au-dessus de la caméra. Le fond est transparent.</li>
        <li>Dans OBS › Paramètres › Stream : service YouTube, connecte la chaîne BCR, puis « Démarrer le streaming ».</li>
        <li>Copie le lien du live YouTube dans ce live et clique « Démarrer le live » : l'app l'affiche.</li>
      </ol>
      <div className="row">
        <button onClick={() => void navigator.clipboard.writeText(OVERLAY_URL).then(() => setCopied(true))}>Copier l'adresse du tableau</button>
        {copied && <span className="muted small">Copiée.</span>}
      </div>
    </section>
  );
}
