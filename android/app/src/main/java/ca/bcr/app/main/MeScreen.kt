package ca.bcr.app.main

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.account.AccountState
import ca.bcr.app.account.Follower
import ca.bcr.app.account.Mode
import ca.bcr.app.design.BcrAvatar
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrHero
import ca.bcr.app.design.BcrHeroCourt
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.BcrTitle
import ca.bcr.app.people.Stars
import ca.bcr.app.people.favorites
import ca.bcr.app.settings.label

/** Ma fiche avant l’association : ce que chaque mode peut déjà faire. */
@Composable
internal fun MeScreen(account: AccountState, stars: Stars, onPlayers: () -> Unit, onClaim: () -> Unit, onSettings: () -> Unit) {
    val (title, body) = when (account.mode.takeIf { account.signedIn }) {
        Mode.Athlete -> R.string.me_title to R.string.me_athlete_body
        Mode.Follower -> R.string.me_follower_title to R.string.me_follower_body
        Mode.Photographer -> R.string.me_photographer_title to R.string.me_photographer_body
        null -> R.string.me_title to R.string.me_guest_body
    }
    BcrPage(
        stringResource(R.string.bcr_tab_me), R.drawable.bcr_menu, stringResource(R.string.account_more_settings), onSettings,
        tint = BcrColors.Action,
    ) {
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(BcrSpace.Lg)) {
            item("hero") {
                BcrHero {
                    BcrHeroCourt()
                    Column(Modifier.fillMaxWidth().padding(BcrSpace.Xl), verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg)) {
                        Row(verticalAlignment = Alignment.Top) {
                            BcrAvatar(84.dp, ring = Color.White)
                            Spacer(Modifier.weight(1f))
                            Row(
                                Modifier.background(Color.White.copy(alpha = 0.18f), CircleShape)
                                    .padding(horizontal = BcrSpace.Md, vertical = BcrSpace.Xs),
                                horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Icon(painterResource(icon(account)), null, Modifier.size(16.dp))
                                Text(account.label(), style = MaterialTheme.typography.bodySmall)
                            }
                        }
                        BcrTitle(stringResource(title).uppercase())
                        Text(
                            stringResource(body), color = Color.White.copy(alpha = 0.85f),
                            style = MaterialTheme.typography.bodyLarge,
                        )
                    }
                }
            }
            item("find") {
                Column(Modifier.padding(vertical = BcrSpace.Lg), verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                    if (account.athlete) BcrButton(stringResource(R.string.me_claim), onClaim, kind = BcrButtonKind.Important)
                    BcrButton(
                        stringResource(R.string.me_find_player), onPlayers,
                        kind = if (account.athlete) BcrButtonKind.Secondary else BcrButtonKind.Important,
                    )
                }
            }
            if (stars.players.isNotEmpty() || account.mode == Mode.Follower) favorites(stars)
        }
    }
}

/** Sa propre fiche, à la racine de l’onglet : le menu ouvre Réglages. */
@Composable
internal fun MyProfile(onSettings: () -> Unit, share: @Composable () -> Unit, content: @Composable () -> Unit) = BcrPage(
    stringResource(R.string.bcr_tab_me), R.drawable.bcr_menu, stringResource(R.string.account_more_settings), onSettings,
    tint = BcrColors.Action, action = share,
) { content() }

private fun icon(account: AccountState): Int = when (account.mode.takeIf { account.signedIn }) {
    Mode.Athlete -> R.drawable.bcr_athlete
    Mode.Follower -> R.drawable.bcr_people
    Mode.Photographer -> R.drawable.bcr_camera
    null -> R.drawable.bcr_person
}
