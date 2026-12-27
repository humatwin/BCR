package ca.bcr.app.journal

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import ca.bcr.app.R
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.data.LocalizedName
import ca.bcr.app.data.Lossy
import ca.bcr.app.data.Person
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrCard
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEmpty
import ca.bcr.app.design.BcrEyebrow
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrFigures
import ca.bcr.app.design.BcrHero
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.BcrTitle
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.english
import ca.bcr.app.design.largeText
import ca.bcr.app.players.Pool
import ca.bcr.app.players.winRate
import ca.bcr.app.reels.Clip
import ca.bcr.app.reels.ClipCard
import ca.bcr.app.reels.Reels
import ca.bcr.app.welcome.message
import ca.bcr.app.welcome.text
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive

/** « Ton mois en chiffres », réponse de `bcr_journal_personal_v1`. */
@Serializable
internal data class PersonalMonth(
    @SerialName("month_name") val name: LocalizedName,
    val player: Person? = null,
    val stats: Stats? = null,
    @Serializable(with = MonthRatings::class) val ratings: List<Rating> = emptyList(),
    val headline: Headline? = null,
    @SerialName("in_journal") val inJournal: Boolean? = null,
    @SerialName("best_highlight") val best: Clip? = null,
) {
    @Serializable
    data class Stats(
        val matches: Int = 0,
        val wins: Int = 0,
        val losses: Int = 0,
        val tournaments: Int = 0,
        @SerialName("games_won") val gamesWon: Int = 0,
        @SerialName("games_lost") val gamesLost: Int = 0,
    )

    /** [change] manque sans cote le mois précédent. */
    @Serializable
    data class Rating(val pool: String, val rating: Double, val change: Double? = null, val provisional: Boolean? = null)

    @Serializable
    data class Headline(val label: LocalizedName, val detail: LocalizedName? = null)
}

internal object MonthRatings : Lossy<PersonalMonth.Rating>(PersonalMonth.Rating.serializer())

internal sealed interface PersonalState {
    data object Loading : PersonalState
    data object Missing : PersonalState
    data class Failed(val failure: Failure) : PersonalState
    data class Ready(val month: PersonalMonth) : PersonalState
}

internal class PersonalViewModel(private val client: BcrClient, private val month: String, private val player: String) : ViewModel() {
    private val current = MutableStateFlow<PersonalState>(PersonalState.Loading)
    val state = current.asStateFlow()
    private var job: Job? = null

    init { load() }

    fun load() {
        job?.cancel()
        current.value = PersonalState.Loading
        job = viewModelScope.launch {
            current.value = try {
                PersonalState.Ready(
                    client.call(
                        "bcr_journal_personal_v1", PersonalMonth.serializer(),
                        mapOf("p_month" to JsonPrimitive(month), "p_player" to JsonPrimitive(player)),
                    ),
                )
            } catch (failure: Failure) {
                if (failure.unpublished) PersonalState.Missing else PersonalState.Failed(failure)
            }
        }
    }
}

/** Accès au mois du titulaire, dans une édition. */
@Composable
internal fun MineCard(onClick: () -> Unit) {
    val shape = RoundedCornerShape(22.dp)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(BcrColors.Raised).clickable(role = Role.Button, onClick = onClick)
            .padding(BcrSpace.Lg),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Lg), verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(44.dp).background(BcrColors.Maple, CircleShape), contentAlignment = Alignment.Center) {
            Icon(painterResource(R.drawable.bcr_chart), null, Modifier.size(22.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(stringResource(R.string.journal_mine), style = MaterialTheme.typography.titleMedium)
            BcrCaption(stringResource(R.string.journal_mine_body))
        }
        Icon(painterResource(R.drawable.bcr_chevron), null, tint = BcrColors.Soft)
    }
}

@Composable
internal fun PersonalScreen(model: PersonalViewModel, onBack: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    BcrPage(stringResource(R.string.journal_mine), onBack) {
        when (val now = state) {
            PersonalState.Loading -> BcrLoading(Modifier.padding(top = 80.dp))
            PersonalState.Missing -> Around {
                BcrEmpty(
                    R.drawable.bcr_chart, stringResource(R.string.journal_missing_title),
                    stringResource(R.string.journal_missing_message),
                )
            }
            is PersonalState.Failed -> Around { BcrFailure(now.failure.message().text(), onRetry = model::load) }
            is PersonalState.Ready -> Month(now.month)
        }
    }
}

@Composable
private fun Month(month: PersonalMonth) {
    val locale = currentLocale()
    val english = locale.english
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(BcrSpace.Lg),
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Section),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
            BcrEyebrow(month.name.text(english))
            month.player?.let { BcrTitle(it.name.uppercase()) }
            val present = month.inJournal == true
            Text(
                stringResource(if (present) R.string.journal_personal_in else R.string.journal_personal_out),
                color = if (present) Color.White else BcrColors.Soft, style = MaterialTheme.typography.bodyLarge,
            )
        }
        month.headline?.takeIf { it.label.text(english).isNotEmpty() }?.let { headline ->
            BcrHero {
                Column(Modifier.fillMaxWidth().padding(BcrSpace.Xl), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(headline.label.text(english), style = MaterialTheme.typography.displayLarge)
                    headline.detail?.text(english)?.takeIf { it.isNotEmpty() }?.let {
                        Text(it, color = Color.White.copy(alpha = 0.85f), style = MaterialTheme.typography.bodyLarge)
                    }
                }
            }
        }
        val stats = month.stats
        if (stats == null || stats.matches == 0) {
            BcrEmpty(
                R.drawable.bcr_calendar, stringResource(R.string.journal_personal_none_title),
                stringResource(R.string.journal_personal_none_message),
            )
        } else {
            val figures = listOf(
                Triple(R.string.journal_personal_matches, "${stats.matches}", null),
                Triple(
                    R.string.journal_personal_record, "${stats.wins}-${stats.losses}",
                    winRate(stats.wins, stats.matches)?.let { stringResource(R.string.percent, it) },
                ),
                Triple(R.string.journal_personal_tournaments, "${stats.tournaments}", null),
                Triple(R.string.journal_personal_games, "${stats.gamesWon}-${stats.gamesLost}", null),
            )
            Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                figures.chunked(if (largeText()) 1 else 2).forEach { line ->
                    Row(Modifier.height(IntrinsicSize.Max), horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                        line.forEach { (title, value, note) -> Figure(stringResource(title), value, note, Modifier.weight(1f)) }
                    }
                }
            }
        }
        if (month.ratings.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                BcrSection(stringResource(R.string.journal_personal_ratings))
                month.ratings.forEach { EndOfMonth(it) }
            }
        }
        month.best?.takeIf(Clip::usable)?.let { clip ->
            var open by rememberSaveable { mutableStateOf(false) }
            if (open) Reels(listOf(clip), clip.id) { open = false }
            Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                BcrSection(stringResource(R.string.reels_mine))
                ClipCard(clip) { open = true }
            }
        }
    }
}

@Composable
private fun Figure(title: String, value: String, note: String?, modifier: Modifier) {
    BcrCard(modifier.fillMaxHeight()) {
        Column(
            Modifier.padding(BcrSpace.Lg).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs),
        ) {
            BcrEyebrow(title)
            Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.Bottom) {
                Text(value, style = MaterialTheme.typography.displayMedium)
                note?.let { BcrCaption(it) }
            }
        }
    }
}

@Composable
private fun EndOfMonth(rating: PersonalMonth.Rating) {
    BcrCard(Modifier.fillMaxWidth()) {
        Row(
            Modifier.padding(BcrSpace.Lg).semantics(mergeDescendants = true) {},
            horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f)) {
                Text(Pool.of(rating.pool)?.let { stringResource(it.title) } ?: rating.pool, style = MaterialTheme.typography.titleMedium)
                if (rating.provisional == true) BcrCaption(stringResource(R.string.rating_provisional))
            }
            Text(Format.whole(rating.rating, currentLocale()), style = MaterialTheme.typography.displayMedium)
            rating.change?.let {
                val color = if (it >= 0.5) BcrColors.Gain else if (it <= -0.5) BcrColors.Accent else BcrColors.Soft
                Text(Format.change(it), color = color, style = BcrFigures.copy(fontWeight = FontWeight.Bold))
            }
        }
    }
}
