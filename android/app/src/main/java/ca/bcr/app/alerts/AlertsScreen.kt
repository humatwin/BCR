package ca.bcr.app.alerts

import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrCard
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrFilter
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.rankings.Board
import ca.bcr.app.welcome.Group

@get:StringRes
internal val Topic.title: Int
    get() = when (this) {
        Topic.Progress -> R.string.alerts_progress
        Topic.Leader -> R.string.alerts_leader
        Topic.Video -> R.string.alerts_video
        Topic.News -> R.string.alerts_news
    }

/** Une alerte n’existe que si la personne l’a choisie ici. [own] : sa fiche est associée. */
@Composable
internal fun AlertsScreen(store: AlertStore, device: AlertDevice, own: Boolean, board: Board?, onBack: () -> Unit) {
    val state by store.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    var allowed by remember { mutableStateOf(device.allowed()) }
    var blocked by remember { mutableStateOf(device.blocked()) }
    val look = {
        allowed = device.allowed()
        blocked = device.blocked()
    }
    LifecycleResumeEffect(device) {
        look()
        onPauseOrDispose {}
    }
    // Le thème touché attend la réponse de la personne à la demande du téléphone.
    var asked by rememberSaveable { mutableStateOf<Topic?>(null) }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        device.answered()
        look()
        asked?.let { topic -> if (allowed) store.set(topic, true, board) }
        asked = null
    }
    val change: (Topic, Boolean) -> Unit = { topic, on ->
        if (on && !allowed && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            asked = topic
            permission.launch(PhoneAlerts.Permission)
        } else if (!on || allowed) {
            store.set(topic, on, board)
        }
    }
    BcrPage(stringResource(R.string.alerts_title), onBack) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(BcrSpace.Lg),
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Section),
        ) {
            if (blocked) {
                Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                    BcrCaption(stringResource(R.string.alerts_blocked))
                    BcrButton(
                        stringResource(R.string.alerts_authorize),
                        {
                            try {
                                context.startActivity(
                                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName),
                                )
                            } catch (_: ActivityNotFoundException) {
                                // Réglage absent sur ce téléphone : le texte dit déjà quoi changer.
                            }
                        },
                        kind = BcrButtonKind.Secondary,
                    )
                }
            }
            val row: @Composable (Topic, Int, Boolean) -> Unit = { topic, icon, enabled ->
                Choice(topic, icon, topic in state.alerts.enabled, enabled) { change(topic, it) }
            }
            Group(stringResource(R.string.alerts_you)) {
                BcrCard { row(Topic.Progress, R.drawable.bcr_trend, own) }
                if (!own) BcrCaption(stringResource(R.string.alerts_account))
            }
            Group(stringResource(R.string.alerts_bcr)) {
                BcrCard {
                    Column {
                        row(Topic.Leader, R.drawable.bcr_cup, true)
                        if (Topic.Leader in state.alerts.enabled) {
                            Row(Modifier.padding(start = BcrSpace.Lg, end = BcrSpace.Lg, bottom = BcrSpace.Md)) {
                                BoardMenu(state.board, store::choose)
                            }
                        }
                        HorizontalDivider(color = BcrColors.Hairline)
                        row(Topic.Video, R.drawable.bcr_play, true)
                        HorizontalDivider(color = BcrColors.Hairline)
                        row(Topic.News, R.drawable.bcr_news, true)
                    }
                }
                BcrCaption(stringResource(R.string.alerts_frequency))
            }
            Group(stringResource(R.string.alerts_widgets)) { BcrCaption(stringResource(R.string.alerts_widget_tip)) }
        }
    }
}

@Composable
private fun BoardMenu(board: Board, onBoard: (Board) -> Unit) =
    BcrFilter(
        stringResource(R.string.alerts_board), stringResource(board.title), Board.entries.map { it to stringResource(it.title) },
        board, active = false, onBoard,
    )

@Composable
private fun Choice(topic: Topic, @DrawableRes icon: Int, on: Boolean, enabled: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().toggleable(on, enabled = enabled, role = Role.Switch, onValueChange = onChange).alpha(if (enabled) 1f else 0.5f)
            .heightIn(min = 56.dp).padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Sm),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(icon), null, Modifier.size(22.dp), BcrColors.Action)
        Text(stringResource(topic.title), Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
        Switch(
            on, null, enabled = enabled,
            colors = SwitchDefaults.colors(checkedThumbColor = Color.White, checkedTrackColor = BcrColors.Action, uncheckedTrackColor = BcrColors.Pill),
        )
    }
}
