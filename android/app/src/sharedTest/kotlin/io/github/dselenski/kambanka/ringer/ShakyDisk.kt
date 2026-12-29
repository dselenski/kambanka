package io.github.dselenski.kambanka.ringer

import java.io.File
import java.io.IOException

/** Диск, който по желание отказва или прекъсва записа по средата. */
internal class ShakyDisk(
    val folder: File,
    private val disk: Disk = FileDisk({ folder }, {}),
) : Disk by disk {
    var failure: IOException? = null
    var cutsAppend = false
    var beforeWrite = {}

    override fun write(
        name: String,
        text: String,
    ) {
        beforeWrite()
        failure?.let { throw it }
        disk.write(name, text)
    }

    override fun append(
        name: String,
        line: String,
    ) {
        failure?.let { throw it }
        if (cutsAppend) {
            File(folder, name).appendText(line.take(1))
            throw IOException("EIO")
        }
        disk.append(name, line)
    }
}

internal class StillTime(
    var now: Long,
) : PhoneTime {
    override fun now() = now

    override fun bootCount() = 7

    override fun elapsedMs() = 1L
}

