package ca.bcr.app.alerts

import ca.bcr.app.events.eventId
import ca.bcr.app.journal.JournalHome
import ca.bcr.app.journal.JournalMonth
import ca.bcr.app.players.PhotoLink
import ca.bcr.app.players.Place
import ca.bcr.app.rankings.Board
import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable

/** Alertes choisies une par une. Rien n’est actif au départ. */
@Serializable
internal enum class Topic { Progress, Leader, Video, News }

/**
 * Choix d’une personne sur cet appareil, avec ce qu’elle a déjà vu. Un repère absent veut dire
 * « jamais relevé » : le premier relevé sert de point de départ et n’annonce rien.
 */
@Serializable
internal data class Alerts(
    val enabled: Set<Topic> = emptySet(),
    val board: Board? = null,
    val checkedAt: Long? = null,
    /** Fiche suivie par [ranks]. */
    val profile: String? = null,
    val ranks: Map<String, Int>? = null,
    val leader: String? = null,
    val videos: List<String>? = null,
    val news: List<String>? = null,
    /** Dernière édition vue, ou texte vide si aucune n’était encore parue. */
    val journal: String? = null,
) {
    fun started(topic: Topic): Boolean = when (topic) {
        Topic.Progress -> ranks != null
        Topic.Leader -> leader != null
        Topic.Video -> videos != null
        Topic.News -> news != null && journal != null
    }

    /** Activer ou couper un thème oublie son repère : les nouveautés manquées ne s’accumulent pas. */
    fun with(topic: Topic, on: Boolean): Alerts {
        val next = copy(enabled = if (on) enabled + topic else enabled - topic)
        return when (topic) {
            Topic.Progress -> next.copy(ranks = null)
            Topic.Leader -> next.copy(leader = null)
            Topic.Video -> next.copy(videos = null)
            Topic.News -> next.copy(news = null, journal = null)
        }
    }

    /** Première liste où le rang s’améliore depuis le dernier relevé de la même fiche. */
    fun climb(player: String, places: List<Place>): Pair<Alerts, Place?> {
        val old = ranks.takeIf { profile == player }
        val better = places.firstOrNull { place -> old?.get(place.key)?.let { place.spot.rank < it } == true }
        return copy(profile = player, ranks = places.associate { it.key to it.spot.rank }) to better
    }

    fun leads(player: String): Pair<Alerts, Boolean> = copy(leader = player) to (leader != null && leader != player)

    fun sawVideos(ids: List<String>): Pair<Alerts, String?> = videos.after(ids).let { (seen, new) -> copy(videos = seen) to new }
    fun sawNews(ids: List<String>): Pair<Alerts, String?> = news.after(ids).let { (seen, new) -> copy(news = seen) to new }

    /** Une alerte par édition, seulement dans les 48 h suivant sa parution. */
    fun sawJournal(latest: JournalHome.Latest?): Pair<Alerts, String?> {
        val month = latest?.month?.takeIf(JournalMonth::isValid) ?: return copy(journal = journal ?: "") to null
        return copy(journal = month) to month.takeIf { journal != null && journal != month && latest.fresh == true }
    }

    companion object {
        private val montreal = ZoneId.of("America/Toronto")

        /** De 22 h à 8 h à Montréal, rien n’est envoyé. Le relevé suivant reprend ce qui a été manqué. */
        fun quiet(now: Long): Boolean = Instant.ofEpochMilli(now).atZone(montreal).hour !in 8..21
    }
}

private val Place.key get() = "${board.name}.${province ?: "CA"}"

/** Une annonce peut changer d’ordre, disparaître puis revenir : elle reste connue. */
private fun List<String>?.after(ids: List<String>): Pair<List<String>, String?> {
    val known = orEmpty()
    val new = ids.filter { it !in known }
    return (new + known).take(100) to new.firstOrNull().takeIf { this != null }
}

/** Ce qu’une alerte raconte. Le texte est composé au dernier moment, dans la langue de l’app. */
internal sealed interface Notice {
    val topic: Topic
    val item: String?

    data class Climb(val name: String, val place: Place) : Notice {
        override val topic get() = Topic.Progress
        override val item get() = null
    }

    data class Leader(val board: Board, val rating: Double) : Notice {
        override val topic get() = Topic.Leader
        override val item get() = board.name
    }

    data class Video(val name: String, override val item: String) : Notice {
        override val topic get() = Topic.Video
    }

    data class News(override val item: String) : Notice {
        override val topic get() = Topic.News
    }

    /** [featured] : la fiche associée figure dans l’édition. */
    data class Journal(val name: String, val month: String, val latest: JournalHome.Latest, val featured: Boolean) : Notice {
        override val topic get() = Topic.News
        override val item get() = month
    }
}

/**
 * Écran demandé par une alerte ou un widget. Tout vient d’une intention qu’une autre app peut imiter :
 * seules les formes connues passent, et l’effet se limite à ouvrir un écran public ou le sien.
 */
internal sealed interface Target {
    data object Me : Target
    data class Rankings(val board: Board) : Target
    data class Video(val id: String) : Target
    data class Edition(val month: String) : Target
    data class News(val id: String) : Target

    companion object {
        fun of(topic: String?, item: String?): Target? = when (Topic.entries.firstOrNull { it.name == topic }) {
            Topic.Progress -> Me
            Topic.Leader -> Rankings(Board.entries.firstOrNull { it.name == item } ?: Board.OM)
            Topic.Video -> item?.takeIf(PhotoLink::isId)?.let(::Video)
            Topic.News -> item?.takeIf(JournalMonth::isValid)?.let(::Edition) ?: eventId(item)?.let(::News)
            null -> null
        }
    }
}
