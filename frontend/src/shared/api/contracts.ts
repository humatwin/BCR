export type RankingCategory = 'MS' | 'WS' | 'MD' | 'WD' | 'XD'

export interface RankingEntry {
  rank: number
  player_name: string
  points: number
  province?: string | null
  previous_rank?: number | null
  player_id?: string | null
  partner_name?: string | null
  partner_player_id?: string | null
}

export interface RankingResponse {
  category: string
  scope: string
  last_updated: string
  rankings: RankingEntry[]
  total_count: number
}

export interface PlayerSearchResult {
  player_id: string
  full_name: string
  member_id?: string | null
  province?: string | null
}

export interface PlayerProfileResponse {
  player_id: string
  full_name: string
  member_id?: string | null
  province?: string | null
  profile_url: string
  rankings: Array<{
    category_code: string
    category_name: string
    rank: number
    points: number
    partner_name?: string | null
    partner_player_id?: string | null
  }>
  last_updated: string
}

export interface TournamentSearchItem {
  tournament_id: string
  name: string
  location?: string | null
  start_date?: string | null
  end_date?: string | null
  image_url?: string | null
  tags: string[]
  tournament_url?: string | null
  draws_url?: string | null
}

export interface TournamentSearchResponse {
  query: string
  source: string
  last_updated: string
  items: TournamentSearchItem[]
  total_count: number
}

export interface NewsResponse {
  source: string
  last_updated: string
  items: Array<{
    id: string
    title: string
    url: string
    image_url?: string | null
    excerpt?: string | null
    published?: string | null
  }>
  total_count: number
}
