package ca.bcr.app.main

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation3.runtime.NavKey
import ca.bcr.app.Services
import ca.bcr.app.account.AccountState
import ca.bcr.app.account.Me
import ca.bcr.app.alerts.AlertsScreen
import ca.bcr.app.alerts.Target
import ca.bcr.app.analyst.AnalystReportScreen
import ca.bcr.app.analyst.AnalystReportViewModel
import ca.bcr.app.analyst.AnalystScreen
import ca.bcr.app.analyst.AnalystViewModel
import ca.bcr.app.design.BcrBar
import ca.bcr.app.design.LocalFaces
import ca.bcr.app.design.LocalOpenPlayer
import ca.bcr.app.design.openWeb
import ca.bcr.app.events.EventScreen
import ca.bcr.app.events.EventSummary
import ca.bcr.app.events.EventViewModel
import ca.bcr.app.events.EventsScreen
import ca.bcr.app.events.EventsViewModel
import ca.bcr.app.events.LocalOpenEvent
import ca.bcr.app.events.LocalOpenMatch
import ca.bcr.app.events.MatchRef
import ca.bcr.app.events.MatchScreen
import ca.bcr.app.events.MatchViewModel
import ca.bcr.app.events.PlanViewModel
import ca.bcr.app.home.HomeScreen
import ca.bcr.app.home.HomeViewModel
import ca.bcr.app.journal.ArchiveScreen
import ca.bcr.app.journal.ArchiveViewModel
import ca.bcr.app.journal.EditionScreen
import ca.bcr.app.journal.EditionViewModel
import ca.bcr.app.journal.JournalMonth
import ca.bcr.app.journal.PersonalScreen
import ca.bcr.app.journal.PersonalViewModel
import ca.bcr.app.live.LiveViewModel
import ca.bcr.app.navigation.Space
import ca.bcr.app.navigation.SpaceNavigation
import ca.bcr.app.people.PlayersScreen
import ca.bcr.app.people.PlayersViewModel
import ca.bcr.app.people.Stars
import ca.bcr.app.people.favorites
import ca.bcr.app.players.AboutScreen
import ca.bcr.app.players.AboutViewModel
import ca.bcr.app.players.AvatarEditor
import ca.bcr.app.players.AvatarViewModel
import ca.bcr.app.players.ClaimScreen
import ca.bcr.app.players.ClaimViewModel
import ca.bcr.app.players.DuelViewModel
import ca.bcr.app.players.HeadToHeadScreen
import ca.bcr.app.players.MineViewModel
import ca.bcr.app.players.PhotoViewer
import ca.bcr.app.players.PlayerContent
import ca.bcr.app.players.PlayerLinks
import ca.bcr.app.players.PlayerScreen
import ca.bcr.app.players.PlayerViewModel
import ca.bcr.app.rankings.RankingsScreen
import ca.bcr.app.rankings.RankingsViewModel
import ca.bcr.app.reels.LocalClips
import ca.bcr.app.settings.SettingsScreen
import ca.bcr.app.settings.SettingsViewModel
import ca.bcr.app.shop.ShopScreen
import ca.bcr.app.share.ShareButton
import kotlinx.serialization.Serializable

/** Écrans ouverts depuis un onglet. Seulement de quoi les rouvrir, jamais un nom de personne ni un jeton. */
@Serializable
internal sealed interface Route : NavKey {
    @Serializable data object Players : Route
    @Serializable data object Settings : Route
    @Serializable data object Alerts : Route
    @Serializable data object Shop : Route
    @Serializable data object Analyst : Route
    /** Rapport de l’Analyste gardé sur l’appareil, ou l’exemple. */
    @Serializable data class Report(val id: String) : Route
    @Serializable data class Journal(val month: String) : Route
    @Serializable data object Archive : Route
    @Serializable data class Player(val id: String) : Route
    @Serializable data class HeadToHead(val player: String, val opponent: String) : Route
    @Serializable data class MyMonth(val month: String) : Route
    @Serializable data object Claim : Route
    @Serializable data object About : Route
    /** [known] : titre et dates publics déjà affichés, absents depuis un lien. */
    @Serializable data class Event(val id: String, val known: EventSummary? = null) : Route
    @Serializable data class Match(val ref: MatchRef) : Route
}

/** L’app après le choix du mode : cinq onglets qui gardent chacun leur position. */
@Composable
internal fun BcrMain(
    services: Services,
    account: AccountState,
    settings: SettingsViewModel,
    language: String?,
    onLanguage: (String) -> Unit,
) {
    val faces by services.people.faces.collectAsStateWithLifecycle()
    val players by services.favorites.items.collectAsStateWithLifecycle(emptyList())
    val stars = Stars(players, services.favorites::toggle)
    val events by services.events.items.collectAsStateWithLifecycle(emptyList())
    LaunchedEffect(players) { services.people.show(players.map { it.id }) }
    val options by settings.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val own = account.ownProfile
    val mineModel = viewModel { MineViewModel(services.client, services.people, onPlaces = services.summary::publish) }
    val mine by mineModel.state.collectAsStateWithLifecycle()
    LaunchedEffect(own) { mineModel.show(own) }
    LifecycleStartEffect(account.user) {
        services.alerts.opened()
        onStopOrDispose {}
    }
    // Une alerte ou un widget choisit l’onglet. L’accueil et les classements finissent d’ouvrir la leur.
    val target by services.alerts.target.collectAsStateWithLifecycle()
    var asked by remember { mutableStateOf<Target?>(null) }
    LaunchedEffect(target) { (target as? Target.Edition)?.let { services.opened(it.month) } }
    CompositionLocalProvider(LocalFaces provides faces, LocalClips provides services.clips) {
        SpaceNavigation(
            Route.serializer(), bar = { space, select -> BcrBar(space, select) }, jump = target?.place,
            onJump = {
                asked = target
                services.alerts.open(null)
            },
        ) { space, route, push, back ->
            val leave = back ?: {}
            val fiche: @Composable (String, @Composable (PlayerViewModel, PlayerLinks) -> Unit) -> Unit = { id, screen ->
                Fiche(services, id, push, { if (account.signedIn) push(Route.Claim) else settings.welcome() }, screen)
            }
            CompositionLocalProvider(
                LocalOpenPlayer provides { push(Route.Player(it)) },
                LocalOpenEvent provides { id, known -> push(Route.Event(id, known)) },
                LocalOpenMatch provides { push(Route.Match(it)) },
            ) {
                when (route) {
                    null -> when (space) {
                        Space.Home -> HomeScreen(
                            viewModel { HomeViewModel(services.client, services.secrets, services.disk) },
                            viewModel { LiveViewModel(services.client) }, services.mine, mine,
                            onEdition = { push(Route.Journal(it)) }, onArchive = { push(Route.Archive) },
                            onPlayers = { push(Route.Players) }, onWeb = { openWeb(context, it) },
                            asked = (asked as? Target.Video)?.id, onAsked = { asked = null },
                        )
                        Space.Rankings -> RankingsScreen(
                            viewModel { RankingsViewModel(services.client, services.people) }, mine,
                            onMine = { mineModel.show(own, places = true) }, onPlayers = { push(Route.Players) },
                            asked = (asked as? Target.Rankings)?.board, onAsked = { asked = null },
                        )
                        Space.Me -> if (own == null) {
                            MeScreen(account, stars, { push(Route.Players) }, { push(Route.Claim) }, { push(Route.Settings) })
                        } else {
                            MyProfile({ push(Route.Settings) }, { ShareButton(services.client, own) }) {
                                fiche(own) { model, links ->
                                    val avatar = viewModel(key = "avatar:$own") { AvatarViewModel(services.client, services.people, own) }
                                    PlayerContent(model, own = true, claim = false, links) { AvatarEditor(own, avatar) }
                                }
                            }
                        }
                        Space.Tournaments -> EventsScreen(viewModel { EventsViewModel(services.client) }, events)
                        Space.More -> MoreScreen(
                            viewModel { PlayersViewModel(services.client, services.people) }, stars, mine,
                            { mineModel.show(own, places = true) }, { push(Route.Players) }, { push(Route.Analyst) }, { push(Route.Settings) },
                        )
                    }
                    Route.Players -> PlayersScreen(viewModel { PlayersViewModel(services.client, services.people) }, stars, leave)
                    Route.Settings -> SettingsScreen(
                        account, options, settings, services.shop, language, onLanguage,
                        onProfile = { push(if (own == null) Route.Claim else Route.About) },
                        onAlerts = { push(Route.Alerts) }, onShop = { push(Route.Shop) }, onBack = leave,
                    )
                    Route.Alerts -> {
                        // La discipline proposée est celle du titulaire.
                        LaunchedEffect(own) { mineModel.show(own, places = true) }
                        AlertsScreen(services.alerts, services.device, own != null, mine.nearby?.board, leave)
                    }
                    Route.Shop -> ShopScreen(services.shop, leave)
                    Route.Analyst -> AnalystScreen(
                        viewModel { AnalystViewModel(services.analyst, services.account.state, services.footage) }, account.signedIn,
                        onSignIn = settings::welcome, onShop = { push(Route.Shop) }, onReport = { push(Route.Report(it)) }, onBack = leave,
                    )
                    is Route.Report -> AnalystReportScreen(
                        // Un autre compte n’ouvre jamais ce rapport.
                        viewModel(key = "rapport:${account.user}") { AnalystReportViewModel(services.analyst, services.footage, route.id, services.example) }, leave,
                    )
                    is Route.Journal -> EditionScreen(
                        viewModel { EditionViewModel(services.client, services.people, route.month) },
                        onArchive = { push(Route.Archive) }, onMine = own?.let { { push(Route.MyMonth(route.month)) } }, onBack = leave,
                    )
                    Route.Archive -> ArchiveScreen(
                        viewModel { ArchiveViewModel(services.client, services.people) },
                        onEdition = { push(Route.Journal(it)) }, onBack = leave,
                    )
                    is Route.Player -> fiche(route.id) { model, links ->
                        // L’association reste possible tant que la personne n’a pas de fiche.
                        val claim = own == null && (!account.signedIn || account.athlete)
                        PlayerScreen(model, stars, route.id == own, claim, links, { ShareButton(services.client, route.id) }, leave)
                    }
                    is Route.HeadToHead -> HeadToHeadScreen(
                        viewModel { DuelViewModel(services.client, services.people, route.player, route.opponent) }, leave,
                    )
                    is Route.MyMonth -> own?.let { player ->
                        PersonalScreen(viewModel { PersonalViewModel(services.client, route.month, player) }, leave)
                    }
                    // L’association faite, la même étape continue avec « Présente-toi ».
                    Route.Claim -> if (own == null) {
                        ClaimScreen(
                            viewModel { ClaimViewModel(services.account) },
                            onDone = { if (services.account.state.value.ownProfile == null) leave() }, onBack = leave,
                        )
                    } else {
                        AboutScreen(viewModel { AboutViewModel(services.client, services.people, own) }, leave, leave, leave)
                    }
                    is Route.Event -> EventScreen(
                        viewModel { EventViewModel(services.client, services.people, route.id, route.known) }, events, services.events::toggle,
                        // Un autre compte relit sa propre intention.
                        plan = account.user?.let { user ->
                            { viewModel(key = "plan:$user") { PlanViewModel(services.client, services.mine, route.id) } }
                        },
                        onWeb = { openWeb(context, it) }, onBack = leave,
                    )
                    is Route.Match -> MatchScreen(viewModel { MatchViewModel(services.client, services.people, route.ref) }, leave)
                    Route.About -> own?.let { player ->
                        AboutScreen(viewModel { AboutViewModel(services.client, services.people, player) }, leave, leave)
                    }
                }
            }
        }
    }
}

private val Target.place: Pair<Space, Route?>
    get() = when (this) {
        Target.Me -> Space.Me to null
        is Target.Rankings -> Space.Rankings to null
        is Target.Video, is Target.News -> Space.Home to null
        is Target.Edition -> Space.Home to Route.Journal(month)
    }

/** Une fiche et ce qu’elle ouvre, dans l’onglet où elle se trouve. */
@Composable
private fun Fiche(
    services: Services,
    id: String,
    push: (Route) -> Unit,
    onClaim: () -> Unit,
    screen: @Composable (PlayerViewModel, PlayerLinks) -> Unit,
) {
    var photo by rememberSaveable { mutableStateOf<String?>(null) }
    screen(
        viewModel(key = id) { PlayerViewModel(services.client, services.people, id) },
        PlayerLinks(
            onDuel = { push(Route.HeadToHead(id, it)) },
            onEdition = { if (JournalMonth.isValid(it)) push(Route.Journal(it)) },
            onClaim = onClaim, onPhoto = { photo = it },
        ),
    )
    photo?.let { PhotoViewer(it, services.photos) { photo = null } }
}
