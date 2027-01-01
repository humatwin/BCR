package ca.bcr.app.analyst

import kotlin.math.max
import kotlin.math.min

// Portage des calculs de `ios/BCR/Analyst/AnalystSummary.swift`.

/** Bilan des échanges d’un côté. Le service suivant peut donner le point sans préciser la nature de la fin. */
internal class RallyHighlights(review: ShuttleReview, opponent: Boolean) {
    val rallies = review.sequences.size
    val shots = review.sequences.sumOf { rally -> rally.strokes.count { it.mine != opponent } }
    private val scored = review.sequences.filter { it.won != null }
    val decided = scored.size
    val endings = scored.count { it.finish != Finish.Unknown }
    val won = scored.count { it.won != opponent }
    val winners = scored.count { it.finish == Finish.Winner && it.won != opponent }
    val faults = scored.count { (it.finish == Finish.Net || it.finish == Finish.Out) && it.won == opponent }

    /** Décrit la couverture des résultats, pas leur précision. Le rapport s’annonce alors incomplet avant tout débit. */
    fun needsPreview(duration: Double): Boolean =
        rallies == 0 || min(decided, endings) * 3 < rallies * 2 || duration > rallies * 90.0
}

/** Familles de coups usuelles au badminton. */
internal enum class ShotGroup(val shots: List<Shot>) {
    Attack(listOf(Shot.Smash, Shot.Drive)),
    Net(listOf(Shot.Net, Shot.Block)),
    Build(listOf(Shot.Clear, Shot.Drop)),
    Defence(listOf(Shot.Lift)),
}

internal enum class RallyLength {
    Short, Medium, Long;

    companion object {
        fun of(strokes: Int) = if (strokes <= 3) Short else if (strokes <= 8) Medium else Long
    }
}

/** Conseils d’entraînement courants. */
internal enum class Advice { LowerLifts, Attack, Vary, Net, Rear, Front, Rotation, Defence, Start, Finish, Split }

/**
 * Profil de jeu d’un côté, construit uniquement à partir des frappes reconnues, de la longueur des échanges
 * et des déplacements mesurés. Aucun résultat de point.
 */
internal class MatchProfile(review: ShuttleReview, opponent: Boolean, doubles: Boolean, movement: Movement?) {
    /** Caméra basse : ni types de coups ni zones, donc ni style ni conseil. */
    val limited = review.limited
    private val played = review.sequences.filter { it.strokes.isNotEmpty() }
    val rallies = played.size
    val strokes = played.sumOf { it.strokes.size }
    private val own = played.flatMap { it.strokes }.filter { it.mine != opponent }
    val shots = own.size
    val counts: Map<Shot, Int> =
        if (limited) emptyMap() else own.map { it.shot }.filter { it != Shot.Unknown && it != Shot.Serve }.groupingBy { it }.eachCount()
    val lengths: Map<RallyLength, Int> = played.groupingBy { RallyLength.of(it.strokes.size) }.eachCount()
    val longest: AutoRally? = played.maxByOrNull { it.strokes.size }

    private val measured = movement?.takeIf { !limited && it.seconds >= 30 }
    val rear: Double? = measured?.let { it.zones.subList(6, 9).sum() / it.seconds }
    val front: Double? = measured?.let { it.zones.subList(0, 3).sum() / it.seconds }
    val parallel: Double? = measured?.takeIf { doubles }?.let { it.parallel / it.seconds }

    /** Frappes reconnues hors service. */
    val classified = counts.values.sum()
    val average = strokes.toDouble() / max(1, rallies)
    val reliable = !limited && classified >= MinimumShots

    fun count(group: ShotGroup): Int = group.shots.sumOf { counts[it] ?: 0 }
    fun share(group: ShotGroup): Double = count(group).toDouble() / max(1, classified)

    val style: ShotGroup? get() = if (reliable) ShotGroup.entries.maxBy(::share) else null

    /** Trois conseils au plus, toujours au moins deux, sauf si la caméra est trop basse. */
    val advice: List<Advice>
        get() {
            if (limited) return emptyList()
            val list = LinkedHashSet<Advice>()
            if (reliable) {
                if (share(ShotGroup.Defence) >= 0.25) list += Advice.LowerLifts
                if (share(ShotGroup.Attack) < 0.15) list += Advice.Attack
                if (share(ShotGroup.Build) >= 0.40) list += Advice.Vary
                if (share(ShotGroup.Net) < 0.15) list += Advice.Net
            }
            if (rear != null && rear >= 0.40) list += Advice.Rear else if (front != null && front >= 0.40) list += Advice.Front
            if (parallel != null) list += if (parallel >= 0.60) Advice.Rotation else if (parallel <= 0.35) Advice.Defence else Advice.Split
            if (rallies >= 5) {
                if (average <= 4) list += Advice.Start else if (average >= 10) list += Advice.Finish
            }
            for (extra in listOf(Advice.Split, Advice.Start)) if (list.size < 3) list += extra
            return list.take(3)
        }

    private companion object {
        /** En dessous, la répartition des coups ne sert pas à orienter les conseils. */
        const val MinimumShots = 20
    }
}
