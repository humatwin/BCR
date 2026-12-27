package ca.bcr.app.main

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation3.runtime.NavKey
import ca.bcr.app.R
import ca.bcr.app.Services
import ca.bcr.app.account.AccountState
import ca.bcr.app.account.Me
import ca.bcr.app.design.BcrBar
import ca.bcr.app.design.BcrEmpty
import ca.bcr.app.design.BcrHeading
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.LocalFaces
import ca.bcr.app.home.HomeScreen
import ca.bcr.app.home.HomeViewModel
import ca.bcr.app.journal.ArchiveScreen
import ca.bcr.app.journal.ArchiveViewModel
import ca.bcr.app.journal.EditionScreen
import ca.bcr.app.journal.EditionViewModel
import ca.bcr.app.navigation.Space
import ca.bcr.app.navigation.SpaceNavigation
import ca.bcr.app.people.PlayersScreen
import ca.bcr.app.people.PlayersViewModel
import ca.bcr.app.people.Stars
import ca.bcr.app.people.favorites
import ca.bcr.app.rankings.RankingsScreen
import ca.bcr.app.rankings.RankingsViewModel
import ca.bcr.app.settings.SettingsScreen
import ca.bcr.app.settings.SettingsViewModel
import kotlinx.serialization.Serializable

/** Écrans ouverts depuis un onglet. Seulement de quoi les rouvrir, jamais un nom ni un jeton. */
@Serializable
internal sealed interface Route : NavKey {
    @Serializable data object Players : Route
    @Serializable data object Settings : Route
    @Serializable data class Journal(val month: String) : Route
    @Serializable data object Archive : Route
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
    val players by services.favorites.players.collectAsStateWithLifecycle(emptyList())
    val stars = Stars(players, services.favorites::toggle)
    LaunchedEffect(players) { services.people.show(players.map { it.id }) }
    val options by settings.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    CompositionLocalProvider(LocalFaces provides faces) {
        SpaceNavigation(Route.serializer(), bar = { space, select -> BcrBar(space, select) }) { space, route, push, back ->
            val leave = back ?: {}
            when (route) {
                null -> when (space) {
                    Space.Home -> HomeScreen(
                        viewModel { HomeViewModel(services.client, services.secrets, services.disk) },
                        onEdition = { push(Route.Journal(it)) }, onArchive = { push(Route.Archive) },
                        onPlayers = { push(Route.Players) }, onWeb = { openWeb(context, it) },
                    )
                    Space.Rankings -> RankingsScreen(
                        viewModel { RankingsViewModel(services.client, services.people) }, onPlayers = { push(Route.Players) },
                    )
                    Space.Me -> MeScreen(account, stars, { push(Route.Players) }, { push(Route.Settings) })
                    Space.Tournaments -> Column(
                        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = BcrSpace.Lg),
                        verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg),
                    ) {
                        BcrHeading(stringResource(R.string.bcr_tab_tournaments))
                        BcrEmpty(
                            R.drawable.bcr_calendar, stringResource(R.string.tournaments_soon_title),
                            stringResource(R.string.tournaments_soon_message),
                        )
                    }
                    Space.More -> MoreScreen(
                        viewModel { PlayersViewModel(services.client, services.people) }, stars,
                        { push(Route.Players) }, { push(Route.Settings) },
                    )
                }
                Route.Players -> PlayersScreen(viewModel { PlayersViewModel(services.client, services.people) }, stars, leave)
                Route.Settings -> SettingsScreen(account, options, settings, language, onLanguage, leave)
                is Route.Journal -> EditionScreen(
                    viewModel { EditionViewModel(services.client, services.people, route.month) },
                    onArchive = { push(Route.Archive) }, onBack = leave,
                )
                Route.Archive -> ArchiveScreen(
                    viewModel { ArchiveViewModel(services.client, services.people) },
                    onEdition = { push(Route.Journal(it)) }, onBack = leave,
                )
            }
        }
    }
}

/** Page web d’une annonce, dans l’onglet intégré du navigateur s’il en offre un. L’adresse reste visible. */
private fun openWeb(context: Context, address: String) {
    val tab = Bundle().apply { putBinder("android.support.customtabs.extra.SESSION", null) }
    try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(address)).putExtras(tab))
    } catch (_: ActivityNotFoundException) {
        // Aucun navigateur sur l’appareil : l’annonce reste lisible.
    }
}
