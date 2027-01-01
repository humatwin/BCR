package ca.bcr.app.analyst

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.data.BcrJson
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** Rapport ouvert et sa vidéo, si elle est encore là ou choisie de nouveau. */
internal class AnalystReportViewModel(
    private val store: AnalystStore,
    private val source: FootageSource,
    private val id: String,
    /** Exemple livré dans l’app. */
    private val example: suspend () -> String,
) : ViewModel() {
    data class View(
        val report: AnalystReport? = null,
        val missing: Boolean = false,
        val video: String? = null,
        val dots: List<ShuttleDot> = emptyList(),
        val attaching: Boolean = false,
        /** Vidéo choisie illisible, ou qui n’est pas celle du rapport. */
        val mismatch: Boolean = false,
    )

    val sample = id == Sample
    private val current = MutableStateFlow(View())
    val state = current.asStateFlow()

    init {
        if (sample) viewModelScope.launch { current.value = View(BcrJson.decodeFromString(AnalystReport.serializer(), example())) }
        else {
            // Après une fermeture par Android, les rapports se relisent d’abord.
            if (store.state.value.reports.none { it.id == id }) store.load()
            viewModelScope.launch {
                store.state.collect { now ->
                    val found = now.reports.firstOrNull { it.id == id }
                    if (found != null && current.value.report == null) open(found)
                    current.update { it.copy(report = found, missing = found == null && !now.busy) }
                }
            }
        }
    }

    private fun open(report: AnalystReport) {
        val replay = store.replay?.takeIf { it.report == id }
        current.update { it.copy(video = replay?.uri) }
        viewModelScope.launch {
            val dots = store.track(report.id)
            current.update { it.copy(dots = dots) }
        }
    }

    /** Une réouverture ne lance aucune analyse et ne modifie pas le rapport. */
    fun attach(uri: String) {
        val report = current.value.report ?: return
        if (current.value.attaching) return
        current.update { it.copy(attaching = true, mismatch = false) }
        viewModelScope.launch {
            val same = try {
                source.open(uri).use { Footage.matches(it.duration, report.duration) }
            } catch (_: AnalystFailure) {
                false
            }
            current.update { it.copy(attaching = false, mismatch = !same, video = if (same) uri else it.video) }
        }
    }

    companion object {
        const val Sample = "exemple"
    }
}
