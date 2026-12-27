package ca.bcr.app.journal

import ca.bcr.app.data.LocalizedName
import ca.bcr.app.data.Lossy
import ca.bcr.app.data.Person
import ca.bcr.app.events.MatchRef
import ca.bcr.app.rankings.Move
import ca.bcr.app.reels.Clip
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Mois d’une édition : toujours un premier du mois, la seule forme acceptée par le serveur. */
internal object JournalMonth {
    private val shape = Regex("(\\d{4})-(\\d{2})-01")

    fun isValid(text: String?): Boolean {
        val (year, month) = shape.matchEntire(text.orEmpty())?.destructured ?: return false
        return year.toInt() in 2025..2100 && month.toInt() in 1..12
    }
}

/** [clip] manque quand le moment fort n’est plus publié : la couverture garde alors le joueur. */
@Serializable
internal data class JournalCover(val player: Person? = null, val caption: LocalizedName? = null, val clip: Clip? = null)

@Serializable
internal data class JournalClip(val clip: Clip, val caption: LocalizedName? = null)

/** Réponse de `bcr_journal_home_v1`. Les comptes à rebours sont rédigés par le serveur. */
@Serializable
internal data class JournalHome(val next: Next? = null, val latest: Latest? = null) {
    @Serializable
    data class Next(@SerialName("days_left") val days: Int? = null, val countdown: LocalizedName)

    /** `fresh` pendant les 48 h qui suivent la parution. */
    @Serializable
    data class Latest(
        val month: String,
        val title: LocalizedName,
        val fresh: Boolean? = null,
        val cover: JournalCover? = null,
        @SerialName("month_name") val name: LocalizedName? = null,
    )

    sealed interface Card {
        data class Fresh(val latest: Latest) : Card
        data class Countdown(val next: Next, val archive: Boolean) : Card
        data class Older(val latest: Latest) : Card
    }

    val card: Card?
        get() {
            val readable = latest?.takeIf { JournalMonth.isValid(it.month) }
            return when {
                readable?.fresh == true -> Card.Fresh(readable)
                next != null -> Card.Countdown(next, archive = latest != null)
                readable != null -> Card.Older(readable)
                else -> null
            }
        }
}

@Serializable
internal data class JournalRank(
    val rank: Int,
    val name: String,
    val province: String? = null,
    val movement: String? = null,
    @SerialName("previous_rank") val previous: Int? = null,
    @SerialName("id_bcr") val id: String? = null,
) {
    val move: Move get() = Move.of(movement, rank, previous)
}

/** Une liste figée à la parution : elle ne suit jamais le classement actuel. */
@Serializable
internal data class JournalList(
    val total: Int? = null,
    @SerialName("board_name") val board: LocalizedName,
    val place: LocalizedName? = null,
    @Serializable(with = JournalRanks::class) val items: List<JournalRank> = emptyList(),
)

@Serializable
internal data class JournalGroup(
    val area: String? = null,
    val age: String? = null,
    val place: LocalizedName? = null,
    @Serializable(with = JournalLists::class) val lists: List<JournalList> = emptyList(),
)

@Serializable
internal data class JournalRankings(
    @Serializable(with = JournalLists::class) val elite: List<JournalList> = emptyList(),
    @Serializable(with = JournalGroups::class) val provinces: List<JournalGroup> = emptyList(),
    @Serializable(with = JournalGroups::class) val ages: List<JournalGroup> = emptyList(),
) {
    val empty: Boolean get() = elite.isEmpty() && provinces.isEmpty() && ages.isEmpty()
}

@Serializable
internal data class JournalMatch(
    @SerialName("event_title") val title: String? = null,
    val draw: String? = null,
    val event: String? = null,
    val day: String? = null,
    val match: String? = null,
) {
    val ref: MatchRef? get() = MatchRef.of(event, day, match)
}

@Serializable
internal data class JournalMention(
    val type: String,
    val title: LocalizedName,
    val rank: Int? = null,
    @Serializable(with = JournalPeople::class) val players: List<Person> = emptyList(),
    val detail: LocalizedName? = null,
    val caption: LocalizedName? = null,
    val games: List<List<Int>>? = null,
    /** Côté gagnant, `A` ou `B`. La première moitié des joueurs forme le côté A. */
    val winner: String? = null,
    val match: JournalMatch? = null,
) {
    /**
     * Les deux côtés d’un match. Un joueur retiré rend le partage incertain : l’app ne montre alors
     * que les noms restants.
     */
    val sides: Pair<List<Person>, List<Person>>?
        get() = if (games == null || players.size !in listOf(2, 4)) null
        else players.take(players.size / 2) to players.drop(players.size / 2)
}

@Serializable
internal data class JournalEdition(
    val month: String,
    @SerialName("month_name") val name: LocalizedName,
    val title: LocalizedName,
    val intro: LocalizedName? = null,
    val matches: Int? = null,
    val cover: JournalCover? = null,
    val rankings: JournalRankings? = null,
    @Serializable(with = JournalMentions::class) val mentions: List<JournalMention> = emptyList(),
    @Serializable(with = JournalClips::class) val highlights: List<JournalClip> = emptyList(),
) {
    val clips: List<JournalClip> get() = highlights.filter { it.clip.usable }.distinctBy { it.clip.id }
    /** Vidéos du lecteur, dans l’ordre de l’édition. Celle de la couverture s’ajoute devant si elle manque. */
    val reels: List<Clip>
        get() = (listOfNotNull(cover?.clip?.takeIf { it.usable && clips.none { item -> item.clip.id == it.id } }) + clips.map { it.clip })

    /** Mentions réunies par type, dans l’ordre du serveur. */
    val groups: List<List<JournalMention>> get() = mentions.groupBy { it.type }.values.toList()
}

@Serializable
internal class JournalEditionReply(val edition: JournalEdition)

@Serializable
internal data class JournalIssue(
    val month: String,
    @SerialName("month_name") val name: LocalizedName,
    val title: LocalizedName,
    val cover: JournalCover? = null,
)

internal object JournalRanks : Lossy<JournalRank>(JournalRank.serializer())
internal object JournalLists : Lossy<JournalList>(JournalList.serializer())
internal object JournalGroups : Lossy<JournalGroup>(JournalGroup.serializer())
internal object JournalPeople : Lossy<Person>(Person.serializer())
internal object JournalClips : Lossy<JournalClip>(JournalClip.serializer())
internal object JournalMentions : Lossy<JournalMention>(JournalMention.serializer())
