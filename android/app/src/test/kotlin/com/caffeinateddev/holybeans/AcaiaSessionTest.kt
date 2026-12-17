package com.caffeinateddev.holybeans

import co.acaia.sdk.AcaiaCentral
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AcaiaSessionTest {
    @Test
    fun simulatedOnyxStreamsAndAcceptsCommandsAcrossConnections() = runBlocking {
        val central = AcaiaCentral.simulated()
        val id = central.scan().first().id
        repeat(2) {
            val session = AcaiaSession(central)
            val events = Channel<Pair<String, Any?>>(Channel.UNLIMITED)
            val job = launch { session.run(id) { name, value -> events.trySend(name to value) } }
            suspend fun waitFor(name: String, matches: (Any?) -> Boolean) = withTimeout(8_000) {
                while (true) {
                    val (event, value) = events.receive()
                    if (event == name && matches(value)) break
                }
            }
            try {
                waitFor("weight") { it is Double }
                assertTrue(session.command("tareAndStartTimer"))
                waitFor("timer") { (it as Map<*, *>)["state"] == "RUNNING" }
                assertTrue(session.command("stopTimer"))
                waitFor("timer") { (it as Map<*, *>)["state"] == "STOPPED" }
                assertTrue(session.command("startTimer"))
                waitFor("timer") { (it as Map<*, *>)["state"] == "RUNNING" }
                assertTrue(session.command("resetTimer"))
                waitFor("timer") { (it as Map<*, *>)["state"] == "READY" && it["ms"] == 0L }
                assertTrue(session.command("tare"))
                assertFalse(session.command("unknown"))
            } finally {
                job.cancelAndJoin()
            }
            assertFalse(session.command("startTimer"))
        }
    }
}
