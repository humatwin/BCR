package ca.bcr.app.opening

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

internal const val FadeMillis = 350
internal const val LimitMillis = 5_000L

internal enum class Opening { Playing, Fading, Done }

/** Le délai de sécurité inclut le fondu et ne repart jamais à la rotation. */
internal class OpeningViewModel : ViewModel() {
    private val phase = MutableStateFlow(Opening.Done)
    val state = phase.asStateFlow()
    private var deadline: Job? = null
    private var fade: Job? = null
    private var started = false

    fun start(reducedMotion: Boolean, restored: Boolean) {
        if (started) return
        started = true
        if (reducedMotion || restored) return
        phase.value = Opening.Playing
        deadline = viewModelScope.launch {
            delay(LimitMillis)
            dismiss()
        }
    }

    fun finish() {
        if (!phase.compareAndSet(Opening.Playing, Opening.Fading)) return
        fade = viewModelScope.launch {
            delay(FadeMillis.toLong())
            dismiss()
        }
    }

    fun dismiss() {
        phase.value = Opening.Done
        deadline?.cancel()
        fade?.cancel()
    }
}
