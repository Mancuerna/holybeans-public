package com.caffeinateddev.holybeans

import android.os.Build
import androidx.annotation.RequiresApi
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.prompt.Generation
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

@RequiresApi(Build.VERSION_CODES.O)
internal class NanoBridge {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val model = lazy { Generation.getClient() }
    private var channel: MethodChannel? = null

    fun install(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "holybeans/nano").also {
            it.setMethodCallHandler { call, result ->
                scope.launch {
                    try {
                        val client = model.value
                        when (call.method) {
                            "status" -> result.success(when (client.checkStatus()) {
                                FeatureStatus.AVAILABLE -> "available"
                                FeatureStatus.DOWNLOADABLE -> "downloadable"
                                FeatureStatus.DOWNLOADING -> "downloading"
                                else -> "unavailable"
                            })
                            "download" -> {
                                client.download().collect {}
                                result.success(client.checkStatus() == FeatureStatus.AVAILABLE)
                            }
                            "benchmarkDevice" -> result.success(mapOf(
                                "device" to Build.MODEL, "android" to Build.VERSION.RELEASE,
                                "model" to client.getBaseModelName(), "tokenLimit" to client.getTokenLimit(),
                            ))
                            "benchmarkTokens", "benchmarkGenerate" -> {
                                val request = generateContentRequest(TextPart(call.argument<String>("prompt")!!)) {
                                    maxOutputTokens = call.argument<Int>("outputTokens")!!
                                    temperature = 0f
                                }
                                if (call.method == "benchmarkTokens") {
                                    result.success(client.countTokens(request).totalTokens)
                                } else {
                                    val answer = client.generateContent(request)
                                    result.success(answer.candidates.map { mapOf("text" to it.text, "finishReason" to it.finishReason) })
                                }
                            }
                            "generate" -> result.success(client.generateContent(call.arguments as String)
                                .candidates.firstOrNull()?.text)
                            else -> result.notImplemented()
                        }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: GenAiException) {
                        result.error("nano_${e.errorCode}", e.message, mapOf("retryMs" to e.retryDelay.toMillis()))
                    } catch (e: Exception) {
                        result.error("nano", e.javaClass.simpleName, null)
                    }
                }
            }
        }
    }

    fun close() {
        channel?.setMethodCallHandler(null)
        scope.cancel()
        if (model.isInitialized()) model.value.close()
    }
}
