// Tableau de score superposé à la vidéo (OBS) et aperçu dans la page Live. Aucun texte n'est interprété comme HTML.
export interface LiveData {
  id: string;
  title: string;
  youtube_id: string | null;
  status: 'scheduled' | 'live' | 'ended';
  player_a: string;
  player_b: string;
  score_a: number;
  score_b: number;
  games_a: number;
  games_b: number;
  server: 'a' | 'b' | null;
  board: boolean;
  revision: number;
  started_at: string | null;
  ended_at: string | null;
  updated_at: string;
}

function Row({ name, games, score, serving }: { name: string; games: number; score: number; serving: boolean }) {
  return (
    <div className="board-row">
      <span className="board-name">{name}</span>
      <span className="board-serve" aria-label={serving ? 'au service' : undefined}>{serving ? '●' : ''}</span>
      <span className="board-games">{games}</span>
      <span className="board-score">{score}</span>
    </div>
  );
}

export function Board({ live }: { live: Pick<LiveData, 'player_a' | 'player_b' | 'score_a' | 'score_b' | 'games_a' | 'games_b' | 'server'> }) {
  return (
    <div className="board" role="img" aria-label={`${live.player_a} ${live.score_a}, ${live.player_b} ${live.score_b}`}>
      <div className="board-logo"><img src="/bcr-icon.png" alt="BCR" /></div>
      <div className="board-rows">
        <Row name={live.player_a} games={live.games_a} score={live.score_a} serving={live.server === 'a'} />
        <Row name={live.player_b} games={live.games_b} score={live.score_b} serving={live.server === 'b'} />
      </div>
    </div>
  );
}
