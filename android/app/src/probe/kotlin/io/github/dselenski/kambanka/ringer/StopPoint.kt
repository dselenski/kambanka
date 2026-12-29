package io.github.dselenski.kambanka.ringer

import java.io.IOException

/**
 * Спира процеса веднъж, точно след избраната стъпка. Помни се на диска, за да
 * важи и след обновяване и преди отключване: само път, стъпка и момент.
 */
internal class StopPoint(
    private val disk: Disk,
    private val time: PhoneTime,
    private val log: RingerLog,
    private val stopProcess: () -> Unit,
) {
    private data class Plan(
        val at: StopStep,
        val notBefore: Long,
    )

    private var plan: Plan? = null
    private var isRead = false

    /**
     * Стъпките преди [notBefore] не се броят: пробата е за звъненето, а не за
     * събуждането, което го подготвя.
     *
     * @throws IOException когато не се е записало; тогава важи старото.
     */
    @Synchronized
    fun set(
        at: StopStep,
        notBefore: Long,
    ) {
        disk.replace(FILE, "${at.path.name} ${at.step} $notBefore")
        plan = Plan(at, notBefore)
        isRead = true
    }

    /** @throws IOException когато старото не е махнато. */
    @Synchronized
    fun clear() {
        disk.delete(FILE)
        plan = null
        isRead = true
    }

    @Synchronized
    fun onStep(
        path: RingPath,
        step: Int,
    ) {
        val current = current() ?: return
        if (current.at != StopStep(path, step) || time.now() < current.notBefore) return
        try {
            clear()
        } catch (_: IOException) {
            // Остане ли на диска, процесът ще спира на всяко събуждане.
            log.add(LogCode.WAKE_FILE_NOT_SAVED)
            return
        }
        stopProcess()
    }

    private fun current(): Plan? {
        if (!isRead) {
            plan = read()
            isRead = true
        }
        return plan
    }

    private fun read(): Plan? =
        try {
            disk.read(FILE)?.split(' ')?.let { (path, step, notBefore) ->
                Plan(StopStep(RingPath.valueOf(path), step.toInt()), notBefore.toLong())
            }
        } catch (_: IOException) {
            null.also { log.add(LogCode.WAKE_FILE_UNREADABLE) }
        }

    private companion object {
        const val FILE = "test-stop.txt"
    }
}
