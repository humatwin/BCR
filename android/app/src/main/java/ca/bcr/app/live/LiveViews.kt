package ca.bcr.app.live

import android.annotation.SuppressLint
import android.content.Intent
import android.view.View
import android.view.ViewGroup
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import ca.bcr.app.R
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrOverlay
import ca.bcr.app.design.BcrRound
import ca.bcr.app.design.BcrSpace

/** Relit la diffusion tant que l’écran est visible, plus souvent quand elle est ouverte. */
@Composable
internal fun FollowLive(model: LiveViewModel, watching: Boolean) {
    val owner = LocalLifecycleOwner.current
    LaunchedEffect(model, watching, owner) {
        owner.repeatOnLifecycle(Lifecycle.State.STARTED) { model.follow(if (watching) 15_000 else 60_000) }
    }
}

@Composable
private fun Badge(onAir: Boolean) {
    val style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.ExtraBold)
    if (!onAir) return Text(stringResource(R.string.live_upcoming).uppercase(), color = BcrColors.Soft, style = style)
    Row(
        Modifier.background(BcrColors.Action, CircleShape).padding(horizontal = BcrSpace.Sm, vertical = 3.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Spacer(Modifier.size(6.dp).background(Color.White, CircleShape))
        Text(stringResource(R.string.live_badge).uppercase(), style = style)
    }
}

/** En haut de l’accueil. Un toucher ouvre le live, l’autre retire l’avis pour ce live. */
@Composable
internal fun LiveBanner(live: Live, onOpen: () -> Unit, onHide: () -> Unit, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(20.dp)
    val spoken = stringResource(if (live.onAir) R.string.live_banner else R.string.live_upcoming_banner, live.title)
    val watch = stringResource(R.string.live_watch)
    Row(
        modifier.fillMaxWidth().clip(shape).background(BcrColors.Chrome)
            .border(1.dp, BcrColors.Action.copy(alpha = if (live.onAir) 0.55f else 0.25f), shape),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            Modifier.weight(1f).clickable(onClickLabel = watch, role = Role.Button, onClick = onOpen).padding(BcrSpace.Md),
            horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f).clearAndSetSemantics { contentDescription = spoken }, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Badge(live.onAir)
                Text(
                    live.title, maxLines = 2, overflow = TextOverflow.Ellipsis,
                    style = MaterialTheme.typography.labelLarge,
                )
                if (live.a.isNotBlank() && live.b.isNotBlank()) BcrCaption("${live.a} – ${live.b}")
            }
            Box(Modifier.size(36.dp).background(BcrColors.Action, CircleShape), contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.bcr_play), null, Modifier.size(18.dp))
            }
        }
        Box(Modifier.size(BcrSpace.Target).clip(CircleShape).clickable(role = Role.Button, onClick = onHide), contentAlignment = Alignment.Center) {
            Icon(painterResource(R.drawable.bcr_close), stringResource(R.string.live_dismiss), Modifier.size(20.dp), BcrColors.Soft)
        }
    }
}

/** Live en plein écran. Quand l’administrateur le termine, la vidéo est retirée et un message le dit. */
@Composable
internal fun LiveScreen(model: LiveViewModel, opened: String, onClose: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    val live = state.live?.takeIf { it.id == opened }
    /** Vue que YouTube demande d’afficher en plein écran. */
    var full by remember { mutableStateOf<Pair<View, WebChromeClient.CustomViewCallback>?>(null) }
    BcrOverlay({ full?.second?.onCustomViewHidden() ?: onClose() }) {
        // En paysage, l’image entière tient dans la hauteur de l’écran.
        val widest = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() } * 1.5f
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()), horizontalAlignment = Alignment.CenterHorizontally) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Sm),
                horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
                    if (live != null) {
                        Badge(live.onAir)
                        Text(live.title, style = MaterialTheme.typography.titleMedium)
                    }
                }
                BcrRound(R.drawable.bcr_close, stringResource(R.string.live_close), onClick = onClose)
            }
            val video = live?.video
            if (!state.known) {
                BcrLoading()
            } else if (video == null) {
                Text(
                    stringResource(R.string.live_ended),
                    Modifier.fillMaxWidth().padding(horizontal = BcrSpace.Lg, vertical = 96.dp).semantics { liveRegion = LiveRegionMode.Polite },
                    style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center,
                )
            } else {
                Video(video, live.title, Modifier.widthIn(max = widest)) { full = it }
                if (live.board) Score(live)
            }
        }
        full?.let { (view, _) -> AndroidView({ view }, Modifier.fillMaxSize().background(Color.Black)) }
    }
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
private fun Video(video: String, title: String, modifier: Modifier, onFull: (Pair<View, WebChromeClient.CustomViewCallback>?) -> Unit) {
    var loading by remember(video) { mutableStateOf(true) }
    var failed by remember(video) { mutableStateOf(false) }
    // Le lecteur web d’Android peut être absent, désactivé ou en mise à jour : le créer fermerait l’app.
    val ready = remember { WebView.getCurrentWebViewPackage() != null }
    var web by remember { mutableStateOf<WebView?>(null) }
    // Hors de l’app, ni image ni son : le direct reprend au retour.
    LifecycleStartEffect(web) {
        web?.onResume()
        onStopOrDispose { web?.onPause() }
    }
    Box(modifier.fillMaxWidth().aspectRatio(16f / 9f), contentAlignment = Alignment.Center) {
        if (ready) AndroidView(
            factory = { context ->
                // Contexte de l’activité : le lecteur suit sa vie et rien d’autre de l’app ne lui est exposé.
                WebView(context).apply {
                    web = this
                    // Sans hauteur fixée, une page de « 100 % » de haut mesure zéro et l’image reste noire.
                    layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                    setBackgroundColor(android.graphics.Color.BLACK)
                    contentDescription = title
                    settings.javaScriptEnabled = true
                    settings.domStorageEnabled = true
                    settings.mediaPlaybackRequiresUserGesture = false
                    settings.allowFileAccess = false
                    settings.allowContentAccess = false
                    settings.setGeolocationEnabled(false)
                    settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
                    webViewClient = object : WebViewClient() {
                        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                            val url = request.url
                            if (!request.isForMainFrame && url.scheme == "https" && Player.allows(url.host)) return false
                            // Un lien touché dans le lecteur s’ouvre dans le navigateur, jamais à la place de l’image.
                            if (url.scheme == "https" && request.hasGesture()) {
                                try {
                                    view.context.startActivity(Intent(Intent.ACTION_VIEW, url))
                                } catch (_: android.content.ActivityNotFoundException) {
                                }
                            }
                            return true
                        }

                        override fun onPageFinished(view: WebView, url: String?) {
                            loading = false
                        }

                        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                            val player = request.url.path?.startsWith("/embed/") == true
                            if (request.isForMainFrame || player) failed = true
                        }
                    }
                    webChromeClient = object : WebChromeClient() {
                        override fun onShowCustomView(view: View, callback: CustomViewCallback) = onFull(view to callback)
                        override fun onHideCustomView() = onFull(null)
                    }
                }
            },
            modifier = Modifier.fillMaxSize(),
            // Le pointage change souvent : la vidéo ne se recharge que pour une autre vidéo.
            update = { view ->
                if (view.tag != video) {
                    view.tag = video
                    val origin = "https://" + view.context.packageName
                    view.loadDataWithBaseURL(origin, Player.page(video, origin), "text/html", "utf-8", null)
                }
            },
            onRelease = { view ->
                web = null
                onFull(null)
                view.stopLoading()
                view.destroy()
            },
        )
        when {
            failed || !ready -> Text(
                stringResource(R.string.live_failed),
                Modifier.fillMaxSize().background(Color.Black).padding(BcrSpace.Lg).semantics { liveRegion = LiveRegionMode.Polite },
                style = MaterialTheme.typography.bodyLarge, textAlign = TextAlign.Center,
            )
            loading -> Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                CircularProgressIndicator(Modifier.size(32.dp), Color.White, 3.dp)
                BcrCaption(stringResource(R.string.live_loading))
            }
        }
    }
}

/** Résumé lisible du pointage : le tableau de l’antenne est dans l’image. */
@Composable
private fun Score(live: Live) {
    val shape = RoundedCornerShape(18.dp)
    Column(
        Modifier.padding(BcrSpace.Lg).fillMaxWidth().background(BcrColors.Raised, shape).border(1.dp, BcrColors.Hairline, shape).padding(BcrSpace.Md),
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        Line(live.a, live.gamesA, live.pointsA, live.server == "a")
        BcrLine()
        Line(live.b, live.gamesB, live.pointsB, live.server == "b")
    }
}

@Composable
private fun Line(name: String, games: Int, points: Int, serving: Boolean) {
    val spoken = stringResource(R.string.live_score_a11y, name, games, points)
    Row(
        Modifier.clearAndSetSemantics { contentDescription = spoken },
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        Spacer(Modifier.size(8.dp).alpha(if (serving) 1f else 0f).background(BcrColors.Action, CircleShape))
        Text(name, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
        val figures = MaterialTheme.typography.titleMedium.copy(fontFeatureSettings = "tnum")
        Text("$games", Modifier.widthIn(min = 28.dp), color = BcrColors.Soft, style = figures, textAlign = TextAlign.End)
        Text(
            "$points", Modifier.widthIn(min = 44.dp), textAlign = TextAlign.End,
            style = figures.copy(fontSize = MaterialTheme.typography.displayMedium.fontSize, fontWeight = FontWeight.ExtraBold),
        )
    }
}
