package ca.bcr.app

import android.animation.ValueAnimator
import android.content.Intent
import android.os.Bundle
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.appcompat.app.AppCompatActivity
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import ca.bcr.app.alerts.PhoneAlerts
import ca.bcr.app.design.BcrTheme
import ca.bcr.app.language.LanguageViewModel
import ca.bcr.app.opening.Opening
import ca.bcr.app.opening.OpeningVideo
import ca.bcr.app.opening.OpeningViewModel
import ca.bcr.app.settings.SettingsViewModel
import ca.bcr.app.welcome.WelcomeViewModel

class MainActivity : AppCompatActivity() {
    private val opening by viewModels<OpeningViewModel>()
    private val language by viewModels<LanguageViewModel> { LanguageViewModel.Factory }
    private val services get() = (application as BcrApp).services
    private val store get() = services.account
    private val welcome by viewModels<WelcomeViewModel> {
        viewModelFactory { initializer { WelcomeViewModel(store) } }
    }
    private val settings by viewModels<SettingsViewModel> {
        viewModelFactory { initializer { SettingsViewModel(store) } }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        val dark = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        enableEdgeToEdge(statusBarStyle = dark, navigationBarStyle = dark)
        // Le lecteur ouvre la ressource une seule fois et signale immédiatement son absence.
        // Une alerte ouvre son écran sans rejouer la vidéo.
        val target = if (savedInstanceState == null) PhoneAlerts.target(intent) else null
        target?.let(services.alerts::open)
        opening.start(!ValueAnimator.areAnimatorsEnabled(), savedInstanceState != null || target != null)
        setContent {
            BcrTheme {
                val phase by opening.state.collectAsStateWithLifecycle()
                val selected by language.selected.collectAsStateWithLifecycle()
                LaunchedEffect(selected) {
                    selected?.let { if (PhoneAlerts.remember(application, it)) services.summary.redraw() }
                }
                if (phase == Opening.Done || phase == Opening.Fading) {
                    BcrRoot(services, welcome, settings, selected, language::select)
                }
                if (phase != Opening.Done) {
                    DisposableEffect(Unit) {
                        val bars = WindowCompat.getInsetsController(window, window.decorView)
                        bars.hide(WindowInsetsCompat.Type.statusBars())
                        onDispose { bars.show(WindowInsetsCompat.Type.statusBars()) }
                    }
                    OpeningVideo(phase, opening::finish, opening::dismiss)
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        PhoneAlerts.target(intent)?.let(services.alerts::open)
    }

    override fun onResume() {
        super.onResume()
        language.refresh()
    }

    override fun onStart() {
        super.onStart()
        val english = resources.configuration.locales[0].language == "en"
        welcome.foreground(if (english) "en" else "fr")
    }

    override fun onStop() {
        opening.dismiss()
        if (!isChangingConfigurations) welcome.background()
        super.onStop()
    }
}
