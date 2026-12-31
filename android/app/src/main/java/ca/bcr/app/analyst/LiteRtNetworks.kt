package ca.bcr.app.analyst

import android.annotation.SuppressLint
import android.content.res.AssetManager
import com.google.ai.edge.litert.Accelerator
import com.google.ai.edge.litert.CompiledModel
import com.google.ai.edge.litert.LiteRtException

/** Réseaux embarqués dans l’app, calculés sur le téléphone. */
internal class LiteRtNetworks(
    private val assets: AssetManager,
    /** Essais sur émulateur seulement : sans carte graphique, une analyse durerait des heures. */
    private val slow: Boolean,
) : Networks {
    /**
     * LiteRT réserve cette option aux essais, mais sans elle il passerait en silence au processeur,
     * beaucoup trop lent pour un match. À revoir à chaque nouvelle version de LiteRT.
     */
    @SuppressLint("RestrictedApi")
    override fun shuttle(): Network = try {
        open("analyst/shuttle.tflite", CompiledModel.Options(Accelerator.GPU).disableAutoFallbackToCpu())
    } catch (failure: AnalystFailure) {
        if (!slow) throw failure
        open("analyst/shuttle.tflite", processor(4))
    }

    override fun people() = open("analyst/person.tflite", processor(2))
    override fun body() = open("analyst/pose.tflite", processor(2))

    private fun processor(threads: Int) =
        CompiledModel.Options(Accelerator.CPU).apply { cpuOptions = CompiledModel.CpuOptions(threads, null, null) }

    private fun open(name: String, options: CompiledModel.Options): Network = safely {
        val model = CompiledModel.create(assets, name, options, null)
        try {
            LiteRtNetwork(model)
        } catch (failure: Throwable) {
            model.close()
            throw failure
        }
    }

    private class LiteRtNetwork(private val model: CompiledModel) : Network {
        private val input = model.createInputBuffers()
        private val output = model.createOutputBuffers()

        override fun run(input: FloatArray): List<FloatArray> = safely {
            this.input[0].writeFloat(input)
            model.run(this.input, output)
            output.map { it.readFloat() }
        }

        override fun close() {
            input.forEach { it.close() }
            output.forEach { it.close() }
            model.close()
        }
    }

    private companion object {
        /** Téléphone sans calcul graphique utilisable, ou bibliothèque absente pour son processeur. */
        inline fun <T> safely(block: () -> T): T = try {
            block()
        } catch (failure: LiteRtException) {
            throw AnalystFailure(Trouble.Unsupported).also { it.initCause(failure) }
        } catch (failure: LinkageError) {
            throw AnalystFailure(Trouble.Unsupported).also { it.initCause(failure) }
        }
    }
}
