import type {
  NewsResponse,
  PlayerProfileResponse,
  PlayerSearchResult,
  RankingCategory,
  RankingResponse,
  TournamentSearchResponse,
} from './contracts'

const apiBaseUrl = (import.meta.env.VITE_BCR_API_BASE_URL ?? '').replace(/\/$/, '')

async function getJson<T>(path: string): Promise<T> {
  if (!apiBaseUrl) {
    throw new Error('BCR API is not configured. The local preview uses mock data.')
  }

  const response = await fetch(apiBaseUrl + path, {
    headers: { Accept: 'application/json' },
  })

  if (!response.ok) {
    throw new Error('BCR API request failed (' + response.status + ')')
  }

  return response.json() as Promise<T>
}

export const bcrApi = {
  nationalRankings: (category: RankingCategory) =>
    getJson<RankingResponse>('/rankings/' + category + '/national'),
  abcRankings: (tier: 'A' | 'B' | 'C', category: RankingCategory) =>
    getJson<RankingResponse>('/abc/' + tier + '/' + category),
  searchPlayers: (query: string) =>
    getJson<PlayerSearchResult[]>('/players/search?q=' + encodeURIComponent(query)),
  playerProfile: (playerId: string) =>
    getJson<PlayerProfileResponse>('/player/' + encodeURIComponent(playerId)),
  searchTournaments: (query: string) =>
    getJson<TournamentSearchResponse>('/tournaments/search?q=' + encodeURIComponent(query)),
  liveTournaments: () => getJson<TournamentSearchResponse>('/tournaments/live'),
  news: () => getJson<NewsResponse>('/news'),
}
