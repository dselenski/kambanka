package io.github.dselenski.kambanka.ringer

import java.io.IOException

/** Картата, каквато е намерена на диска. */
internal sealed interface StoredMap {
    /** Още няма нито едно име. */
    data object None : StoredMap

    /** Файлът е повреден, по-нов или не се отваря: звъни се с общ екран (BR4.9). */
    data object Unreadable : StoredMap

    data class Ready(
        val map: RingMap,
    ) : StoredMap
}

/**
 * Файловете на Ringer. Не пази ред на действията: вика се само от [RingerCore],
 * едно по едно.
 *
 * [open] е паметта, достъпна преди отключване. В нея се пишат само моменти,
 * числа, ключове и кодове: методите нямат поле за друго. [guarded] е защитената
 * памет с имената и е null преди първото отключване.
 */
internal class RingerStore(
    private val open: Disk,
    private val guarded: () -> Disk?,
    private val codec: RingerCodec,
    private val log: RingerLog,
) {
    private var map: StoredMap? = null
    private var presses: List<RingPress>? = null
    private var traces: List<RingTrace>? = null
    private var wake: RingerWake? = null
    private var texts: RingTexts? = null

    fun hasMap(): Boolean = open.exists(MAP)

    fun map(): StoredMap = map ?: readMap().also { map = it }

    private fun readMap(): StoredMap =
        try {
            open.read(MAP)?.let { StoredMap.Ready(codec.map(it)) } ?: StoredMap.None
        } catch (_: IOException) {
            unreadableMap()
        } catch (_: UnreadableDocument) {
            unreadableMap()
        }

    private fun unreadableMap(): StoredMap {
        log.add(LogCode.MAP_UNREADABLE)
        return StoredMap.Unreadable
    }

    /** Пише картата настрани; не пипа приетата. */
    fun putMapAside(text: String) = open.write(MAP + ASIDE, text)

    /** Слага картата, писана настрани, на мястото на старата. Това е приемането (К1). */
    fun acceptMap(next: RingMap) {
        open.rename(MAP + ASIDE, MAP)
        map = StoredMap.Ready(next)
    }

    fun dropMapAside() = removeQuietly { open.delete(MAP + ASIDE) }

    /** @throws IOException и когато защитената памет още е заключена. */
    fun writeTexts(
        next: RingTexts,
        text: String,
    ) = (guarded() ?: throw IOException("Защитената памет е заключена.")).replace(next.fileName(), text)

    /** Имената за картата или null, когато ги няма или телефонът не е отключван. */
    fun texts(map: RingMap): RingTexts? {
        texts?.takeIf { it.isFor(map) }?.let { return it }
        val disk = guarded() ?: return null
        val found =
            try {
                disk.read(textsName(map.dataSetId, map.mapVersion))?.let(codec::texts)
            } catch (_: IOException) {
                null.also { log.add(LogCode.TEXTS_UNREADABLE) }
            } catch (_: UnreadableDocument) {
                null.also { log.add(LogCode.TEXTS_UNREADABLE) }
            }
        return found?.takeIf { it.isFor(map) }?.also { texts = it }
    }

    /** Маха текстовете на всички карти освен [map]. */
    fun dropOldTexts(map: RingMap) =
        removeQuietly {
            val current = textsName(map.dataSetId, map.mapVersion)
            guarded()?.let { disk ->
                disk.names().filter { it.startsWith(TEXTS) && it != current }.forEach(disk::delete)
            }
        }

    /** @throws IOException когато файлът не се чете. */
    fun presses(): List<RingPress> =
        presses ?: open
            .lines(PRESSES)
            .mapNotNull { readLine(it, codec::press) }
            .also { presses = it }

    /** @throws IOException когато редът не е потвърден на диска. */
    fun addPress(press: RingPress) {
        val known = presses()
        try {
            open.append(PRESSES, codec.write(press))
        } catch (failure: IOException) {
            // Какво е останало на диска, се чете наново.
            presses = null
            throw failure
        }
        presses = known + press
    }

    /**
     * Маха погълнатите натискания. Последното от базата остава, за да се знае
     * номерът му и без да се чете картата.
     */
    fun dropAbsorbedPresses(map: RingMap) =
        removeQuietly {
            val own = presses().filter { it.dataSetId == map.dataSetId }
            val left = own.filterIndexed { index, press -> press.pressNumber > map.lastPressNumber || index == own.lastIndex }
            open.replace(PRESSES, left.joinToString("") { codec.write(it) + "\n" })
            presses = left
        }

    fun traces(): List<RingTrace> =
        traces ?: try {
            open.lines(TRACES).mapNotNull { readLine(it, codec::trace) }.also { traces = it }
        } catch (_: IOException) {
            log.add(LogCode.TRACES_UNREADABLE)
            emptyList()
        }

    /** @throws IOException когато редът не е потвърден на диска. */
    fun addTrace(trace: RingTrace) {
        val all = traces() + trace
        if (all.size > MAX_TRACES) {
            keepTraces(all.takeLast(MAX_TRACES))
            return
        }
        try {
            open.append(TRACES, codec.write(trace))
        } catch (failure: IOException) {
            traces = null
            throw failure
        }
        traces = all
    }

    /** @throws IOException когато файлът не е сменен. */
    fun keepTraces(left: List<RingTrace>) {
        open.replace(TRACES, left.joinToString("") { codec.write(it) + "\n" })
        traces = left
    }

    fun wake(): RingerWake = wake ?: readWake().also { wake = it }

    private fun readWake(): RingerWake {
        val found =
            try {
                open.read(WAKE)?.let(codec::wake)
            } catch (_: IOException) {
                null.also { log.add(LogCode.WAKE_FILE_UNREADABLE) }
            } catch (_: UnreadableDocument) {
                null.also { log.add(LogCode.WAKE_FILE_UNREADABLE) }
            }
        return found ?: RingerWake(emptyList(), ringNowSince = null, ringNowStartedAt = null)
    }

    /** Важи веднага; ако дискът откаже, до края на процеса е само в паметта. */
    fun saveWake(next: RingerWake) {
        if (next == wake()) return
        wake = next
        try {
            open.replace(WAKE, codec.write(next))
        } catch (_: IOException) {
            log.add(LogCode.WAKE_FILE_NOT_SAVED)
        }
    }

    private fun <T> readLine(
        line: String,
        read: (String) -> T,
    ): T? =
        try {
            read(line)
        } catch (_: UnreadableDocument) {
            log.add(LogCode.LINE_SKIPPED)
            null
        }

    /** Излишен файл не пречи на нищо: маха се при следващата карта. */
    private fun removeQuietly(remove: () -> Unit) =
        try {
            remove()
        } catch (_: IOException) {
            log.add(LogCode.OLD_FILES_NOT_REMOVED)
        }

    private fun RingTexts.isFor(map: RingMap) = dataSetId == map.dataSetId && mapVersion == map.mapVersion

    private fun RingTexts.fileName() = textsName(dataSetId, mapVersion)

    /** Номерът на базата влиза в името като число, за да не стане път до друг файл. */
    private fun textsName(
        dataSetId: String,
        mapVersion: Int,
    ) = "$TEXTS-$mapVersion-${dataSetId.hashCode().toUInt()}.json"

    companion object {
        const val MAP = "ring-map.json"
        const val TEXTS = "ring-texts"
        const val PRESSES = "presses.jsonl"
        const val TRACES = "traces.jsonl"
        const val WAKE = "ringer-wake.json"
        const val MAX_TRACES = 1000
    }
}
