package com.caffeinateddev.holybeans

import android.content.Context
import co.acaia.sdk.AcaiaCentral
import co.acaia.sdk.AcaiaScale
import co.acaia.sdk.RawPacket
import co.acaia.sdk.WeightUnit
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** One SDK central per Flutter engine, with a separate lifetime for each connection. */
internal class AcaiaBridge(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "holybeans/acaia")
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val central = AcaiaCentral(context.applicationContext)
    private var session: AcaiaSession? = null
    private var job: Job? = null
    private var token: Int? = null

    init {
        channel.setMethodCallHandler { call, result ->
            val key = requireNotNull(call.argument<Int>("session"))
            when (call.method) {
                "connect" -> {
                    val id = requireNotNull(call.argument<String>("id"))
                    val previous = job
                    token = key
                    val next = AcaiaSession(central)
                    session = next
                    job = scope.launch {
                        previous?.cancelAndJoin()
                        try {
                            next.run(id) { event, value ->
                                if (token == key) channel.invokeMethod(event, mapOf("session" to key, "value" to value))
                            }
                            if (token == key) channel.invokeMethod("lost", mapOf("session" to key))
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (error: Exception) {
                            if (token == key) channel.invokeMethod(
                                "lost", mapOf("session" to key, "value" to error.toString()),
                            )
                        }
                    }
                    // Dart waits for the first weight, and can cancel even during the scan.
                    result.success(null)
                }
                "disconnect" -> {
                    if (token != key) {
                        result.success(null)
                    } else {
                        token = null
                        session = null
                        val closing = job
                        scope.launch {
                            closing?.cancelAndJoin()
                            result.success(null)
                        }
                    }
                }
                "command" -> {
                    val command = requireNotNull(call.argument<String>("command"))
                    val target = session
                    scope.launch {
                        try {
                            result.success(token == key && target?.command(command) == true)
                        } catch (error: Exception) {
                            result.error("acaia", error.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        token = null
        channel.setMethodCallHandler(null)
        scope.cancel()
    }
}

/** All SDK flows complete when the link ends. Only a selected address may be opened. */
internal class AcaiaSession(private val central: AcaiaCentral) {
    private var scale: AcaiaScale? = null

    suspend fun run(id: String, emit: (String, Any?) -> Unit) {
        val found = withTimeoutOrNull(12_000) {
            central.scan().first { it.id.equals(id, ignoreCase = true) }
        } ?: error("Selected Acaia not found")
        val connected = central.connect(found)
        scale = connected
        try {
            coroutineScope {
                launch { connected.batteryUpdates.collect { emit("battery", it) } }
                launch {
                    connected.timerUpdates.collect {
                        emit("timer", mapOf("ms" to it.elapsed.inWholeMilliseconds, "state" to it.state?.name))
                    }
                }
                // These models send physical key events the SDK skips in its timer flow.
                val name = connected.name.uppercase()
                if (listOf("PEARL", "ACAIAP", "LUNAR-", "ACAIAL", "PROCHBT", "INFOS", "PYXIS").any(name::startsWith)) {
                    launch {
                        connected.rawPackets.collect {
                            if (it.direction == RawPacket.Direction.RECEIVED) emit("packet", it.bytes)
                        }
                    }
                }
                // On Cinco and Pyxis the SDK needs status to interpret the decimal places.
                val needsUnit = name.startsWith("CINCO") || name.startsWith("PYXIS")
                if (needsUnit) {
                    connected.requestStatus()
                    connected.statusUpdates.first { it.unit != null }
                }
                // Skip a replayed weight that could predate the first known unit.
                connected.weightUpdates.drop(if (needsUnit) 1 else 0).collect {
                    val grams = if (it.unit == WeightUnit.OUNCES) it.doubleValue * 28.349523125 else it.doubleValue
                    emit("weight", grams)
                }
            }
        } finally {
            scale = null
            withContext(NonCancellable) { connected.disconnect() }
        }
    }

    suspend fun command(command: String): Boolean {
        val current = scale ?: return false
        when (command) {
            "tare" -> current.tare()
            "startTimer" -> {
                // These two models ignore Start from the stopped state (section 5.5).
                val name = current.name.uppercase()
                if (name.startsWith("ACAIAM-O") || name.startsWith("ACAIAS-P")) {
                    current.resetTimer()
                }
                current.startTimer()
            }
            "stopTimer" -> current.stopTimer()
            "resetTimer" -> {
                current.stopTimer()
                current.resetTimer()
            }
            "tareAndStartTimer" -> {
                current.stopTimer()
                current.resetTimer()
                current.tare()
                current.startTimer()
            }
            else -> return false
        }
        return true
    }
}
