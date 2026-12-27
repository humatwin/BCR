package ca.bcr.app.language

import androidx.appcompat.app.AppCompatDelegate
import androidx.core.os.LocaleListCompat
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow

internal interface LanguagePreference {
    fun read(): String?
    fun write(tag: String)
}

private object DeviceLanguage : LanguagePreference {
    override fun read() = AppCompatDelegate.getApplicationLocales()[0]?.language
    override fun write(tag: String) =
        AppCompatDelegate.setApplicationLocales(LocaleListCompat.forLanguageTags(tag))
}

internal class LanguageViewModel(private val preference: LanguagePreference) : ViewModel() {
    private val choice = MutableStateFlow<String?>(null)
    val selected = choice.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        choice.value = preference.read()?.takeIf { supported(it) }
    }

    fun select(tag: String) {
        if (!supported(tag) || tag == choice.value) return
        preference.write(tag)
        choice.value = tag
    }

    private fun supported(tag: String) = tag == "fr" || tag == "en"

    companion object {
        val Factory: ViewModelProvider.Factory = viewModelFactory {
            initializer { LanguageViewModel(DeviceLanguage) }
        }
    }
}
