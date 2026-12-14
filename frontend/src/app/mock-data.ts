export type PreviewResource = {
  id: string
  title: string
  contract: string
  description: string
}

export const previewResources: PreviewResource[] = [
  { id: 'rankings', title: 'Rankings', contract: 'RankingResponse', description: 'National and ABC response shapes are typed and ready for integration.' },
  { id: 'players', title: 'Players', contract: 'PlayerSearchResult', description: 'Search results and player profile contracts are mapped.' },
  { id: 'tournaments', title: 'Tournaments', contract: 'TournamentSearchResponse', description: 'Calendar, tournament search, and draw contracts are mapped.' },
]
