package io.github.dselenski.kambanka

import io.github.dselenski.kambanka.ringer.PendingReason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Пробен тест за JUnit и JaCoCo: тестът тръгва, вижда contracts/ и минава през наш клас. */
class ToolsTest {
    @Test
    fun `JUnit вижда примерите и нашите класове`() {
        val contracts = File(checkNotNull(System.getProperty("kambanka.contracts")) { "Няма път до contracts/." })
        assertTrue("$contracts", File(contracts, "what-rings").isDirectory)
        assertEquals(PendingReason("ring", 1), PendingReason("ring", null).copy(wakeId = 1))
    }
}
