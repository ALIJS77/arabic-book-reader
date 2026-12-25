package com.mybooks.line_reader

import android.os.Handler
import android.os.Looper
import com.googlecode.tesseract.android.TessBaseAPI
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class LineReaderPlugin : FlutterPlugin {
    private var channel: MethodChannel? = null
    private var reader: LineReader? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val r = LineReader()
        reader = r
        channel = MethodChannel(binding.binaryMessenger, "book_reader/ocr").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> r.read(
                        call.argument<Int>("lane")!!, call.argument<String>("data")!!,
                        call.argument<String>("model")!!, call.argument<String>("image")!!, result,
                    )
                    "rest" -> { r.rest(); result.success(null) }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        reader?.stop()
        channel = null
        reader = null
    }
}

/**
 * Reads pictures of single text lines with Tesseract, one line per lane at a
 * time. A lane is a thread with engines of its own: an engine is only ever
 * touched by the thread that made it, and stays loaded from line to line.
 */
private class LineReader {
    private class Lane {
        val thread = Executors.newSingleThreadExecutor()
        val engines = HashMap<String, TessBaseAPI>()

        fun free() {
            engines.values.forEach { it.recycle() }
            engines.clear()
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private val lanes = List(LANES) { Lane() }

    /** [data] is the folder that holds tessdata/[model].traineddata. */
    fun read(lane: Int, data: String, model: String, image: String, result: MethodChannel.Result) {
        val l = lanes[lane % LANES]
        l.thread.execute {
            try {
                val api = l.engines[model] ?: load(data, model).also { l.engines[model] = it }
                api.setImage(File(image))
                val hocr = api.getHOCRText(0)
                api.clear()
                main.post { result.success(hocr) }
            } catch (e: Throwable) {
                main.post { result.error("OCR", e.toString(), null) }
            }
        }
    }

    private fun load(data: String, model: String): TessBaseAPI {
        val api = TessBaseAPI()
        if (!api.init(data, model)) {
            api.recycle()
            throw IllegalStateException("could not load $model")
        }
        api.pageSegMode = TessBaseAPI.PageSegMode.PSM_RAW_LINE // the image is one text line
        // no second try on the inverted image of a doubtful line: print is black on white
        api.setVariable("tessedit_do_invert", "0")
        return api
    }

    /** Frees the memory of the engines; the next line loads them again. */
    fun rest() = lanes.forEach { l -> l.thread.execute { l.free() } }

    fun stop() {
        rest()
        lanes.forEach { it.thread.shutdown() }
    }

    companion object {
        const val LANES = 4 // as many as the fast cores of a common phone
    }
}
