package essai

import android.app.Activity
import android.graphics.BitmapFactory
import android.os.Bundle
import android.util.Log
import com.google.ai.edge.litert.Accelerator
import com.google.ai.edge.litert.CompiledModel
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import java.io.File
import kotlin.concurrent.thread

/** Essai isolé : `--es quoi volant|joueurs --es modele nom --es calcul cpu|gpu`. */
class Main : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val dir = getExternalFilesDir(null)!!
        val model = intent.getStringExtra("modele")!!
        val gpu = intent.getStringExtra("calcul") == "gpu"
        thread {
            try { if (intent.getStringExtra("quoi") == "volant") shuttle(dir, model, gpu) else players(dir, model) }
            catch (e: Throwable) { Log.e("Essai", "ECHEC", e) }
            Log.i("Essai", "FIN")
        }
    }

    private fun shuttle(dir: File, model: String, gpu: Boolean) {
        var t = System.nanoTime()
        val options = CompiledModel.Options(if (gpu) Accelerator.GPU else Accelerator.CPU)
        CompiledModel.create(File(dir, "$model.tflite").path, options, null).use { net ->
            Log.i("Essai", "chargement ${(System.nanoTime() - t) / 1_000_000} ms")
            val input = net.createInputBuffers(); val output = net.createOutputBuffers()
            for (file in dir.listFiles { f -> f.name.startsWith("lot") }!!.sorted()) {
                val raw = file.readBytes()
                input[0].writeFloat(FloatArray(raw.size) { (raw[it].toInt() and 255) / 255f })
                t = System.nanoTime(); net.run(input, output); val y = output[0].readFloat()
                Log.i("Essai", "${file.name} ${(System.nanoTime() - t) / 1_000_000} ms")
                val size = 288 * 512
                Log.i("Essai", "pics " + (0 until 8).joinToString(" ") { k ->
                    var best = k * size; for (i in k * size until (k + 1) * size) if (y[i] > y[best]) best = i
                    "${best - k * size}:%.4f".format(java.util.Locale.ROOT, y[best])
                })
            }
        }
    }

    private fun players(dir: File, model: String) {
        val options = PoseLandmarker.PoseLandmarkerOptions.builder()
            .setBaseOptions(BaseOptions.builder().setModelAssetBuffer(java.nio.channels.FileChannel.open(File(dir, "$model.task").toPath()).use { it.map(java.nio.channels.FileChannel.MapMode.READ_ONLY, 0, it.size()) }).build())
            .setRunningMode(RunningMode.IMAGE).setNumPoses(4).setMinPoseDetectionConfidence(0.3f).setMinPosePresenceConfidence(0.3f).build()
        PoseLandmarker.createFromOptions(this, options).use { net ->
            File(dir, "$model.jsonl").printWriter().use { out ->
                var spent = 0L; val files = File(dir, "images").listFiles()!!.sorted()
                for (file in files) {
                    val image = BitmapImageBuilder(BitmapFactory.decodeFile(file.path)).build()
                    val t = System.nanoTime(); val found = net.detect(image); spent += System.nanoTime() - t
                    val people = found.landmarks().joinToString(",", "[", "]") { p ->
                        listOf(27, 28).joinToString(",", "[", "]") { "[${p[it].x()},${p[it].y()},${p[it].visibility().orElse(0f)}]" }
                    }
                    out.println("""{"image":"${file.name}","chevilles":$people}""")
                }
                Log.i("Essai", "$model ${files.size} images, ${spent / 1_000_000 / files.size} ms par image")
            }
        }
    }
}
