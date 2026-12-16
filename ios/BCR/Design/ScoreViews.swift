import SwiftUI

/// Manches d'un match : quel côté a gagné chacune. Logique pure, testée dans `ScoreTests`.
enum GameScore {
    /// Pour chaque manche `[a, b]`, vrai si le côté lu en premier l'a gagnée, faux s'il l'a perdue,
    /// nil si la manche est illisible ou à égalité (aucun chiffre en rouge alors).
    static func firstWon(_ games: [[Int]]) -> [Bool?] {
        games.map { game in
            guard game.count == 2, game[0] != game[1] else { return nil }
            return game[0] > game[1]
        }
    }

    /// Points d'un côté par manche (0 = côté A, 1 = côté B), dans l'ordre des manches.
    static func points(_ games: [[Int]], side: Int) -> [Int] {
        games.map { $0.count == 2 ? $0[side] : 0 }
    }

    /// Le côté `side` a-t-il gagné la manche `game` ?
    static func sideWon(_ game: [Int], side: Int) -> Bool {
        guard game.count == 2, game[0] != game[1] else { return false }
        return side == 0 ? game[0] > game[1] : game[1] > game[0]
    }

    /// Pourcentage de victoires arrondi, ou nil sans match.
    static func winRate(wins: Int, matches: Int) -> Int? {
        matches > 0 ? Int((Double(wins) / Double(matches) * 100).rounded()) : nil
    }
}

/// Manches sur une ligne, du point de vue d'un joueur : « 21-15 · 18-21 · 21-19 ». Les points du
/// joueur sont en rouge dans les manches qu'il a gagnées, pour voir d'un coup d'œil s'il a gagné.
struct BCRScoreLine: View {
    /// Manches `[joueur, adversaires]`.
    let games: [[Int]]
    var font: Font = Brand.TypeStyle.figures

    var body: some View {
        let valid = games.filter { $0.count == 2 }
        valid.enumerated().reduce(Text(verbatim: "")) { line, item in
            let (index, game) = item
            let won = game[0] > game[1]
            let own = Text(verbatim: "\(game[0])")
                .foregroundColor(won ? Brand.action : Brand.white)
                .fontWeight(won ? .heavy : .semibold)
            let rest = Text(verbatim: "-\(game[1])").foregroundColor(Brand.white)
            let separator = index > 0 ? Text(verbatim: " · ").foregroundColor(Brand.soft) : Text(verbatim: "")
            return line + separator + own + rest
        }
        .font(font)
        .accessibilityLabel(Text(verbatim: BCRFormat.games(valid)))
    }
}

/// Points d'un côté, manche par manche, en colonnes : rouges dans les manches que ce côté a gagnées.
struct BCRSideGames: View {
    let games: [[Int]]
    /// 0 pour le côté A, 1 pour le côté B.
    let side: Int
    var font: Font = Brand.TypeStyle.bigFigure
    var width: CGFloat = 32

    var body: some View {
        HStack(spacing: Brand.Space.md) {
            ForEach(Array(games.enumerated()), id: \.offset) { _, game in
                let won = GameScore.sideWon(game, side: side)
                Text(verbatim: game.count == 2 ? "\(game[side])" : "–")
                    .font(font)
                    .foregroundStyle(won ? Brand.action : Brand.white)
                    .frame(minWidth: width)
            }
        }
    }
}
