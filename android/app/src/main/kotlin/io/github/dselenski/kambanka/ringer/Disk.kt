package io.github.dselenski.kambanka.ringer

import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/**
 * Папка с файлове. Щом метод се върне, направеното е потвърдено на диска.
 * При провал хвърля [IOException].
 */
internal interface Disk {
    /** Цялото съдържание или null, когато файлът го няма. */
    fun read(name: String): String?

    /** Пише нов файл докрай. Файл със същото име се презаписва. */
    fun write(
        name: String,
        text: String,
    )

    /** Слага [from] на мястото на [to] наведнъж. */
    fun rename(
        from: String,
        to: String,
    )

    /** Добавя един ред. При провал файлът остава с предишните си редове. */
    fun append(
        name: String,
        line: String,
    )

    fun delete(name: String)

    fun exists(name: String): Boolean

    fun names(): List<String>
}

/** Сменя целия файл наведнъж: при провал старият остава. */
internal fun Disk.replace(
    name: String,
    text: String,
) {
    val aside = name + ASIDE
    write(aside, text)
    rename(aside, name)
}

/** Край на името на файл, който още не е на мястото си. */
internal const val ASIDE = ".new"

/** Редовете на файл с по един документ на ред. Недописан край се прескача. */
internal fun Disk.lines(name: String): List<String> =
    read(name)
        .orEmpty()
        .substringBeforeLast('\n', missingDelimiterValue = "")
        .lines()
        .filter { it.isNotEmpty() }

/** Истинската папка. [syncFolder] потвърждава на диска смяната на име в нея. */
internal class FileDisk(
    private val folder: () -> File,
    private val syncFolder: (File) -> Unit,
) : Disk {
    override fun read(name: String): String? {
        val file = file(name)
        return if (file.exists()) FileInputStream(file).use { it.readBytes().decodeToString() } else null
    }

    override fun write(
        name: String,
        text: String,
    ) = FileOutputStream(file(name)).use {
        it.write(text.encodeToByteArray())
        it.fd.sync()
    }

    override fun rename(
        from: String,
        to: String,
    ) {
        Files.move(file(from).toPath(), file(to).toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        syncFolder(folder())
    }

    override fun append(
        name: String,
        line: String,
    ) = RandomAccessFile(file(name), "rw").use { file ->
        val end = file.endOfLastLine()
        file.setLength(end)
        try {
            file.seek(end)
            file.write((line + "\n").encodeToByteArray())
            file.fd.sync()
        } catch (failure: IOException) {
            // Ред, за който се казва „не се записа“, не бива да остане.
            try {
                file.setLength(end)
            } catch (second: IOException) {
                failure.addSuppressed(second)
            }
            throw failure
        }
    }

    override fun delete(name: String) {
        Files.deleteIfExists(file(name).toPath())
    }

    override fun exists(name: String): Boolean = file(name).exists()

    override fun names(): List<String> = folder().list()?.toList().orEmpty()

    private fun file(name: String) = File(folder(), name)

    /** Мястото след последния пълен ред: недописаният край не е бил потвърден. */
    private fun RandomAccessFile.endOfLastLine(): Long {
        var end = length()
        while (end > 0) {
            seek(end - 1)
            if (read() == '\n'.code) return end
            end--
        }
        return 0
    }
}

/** Дали провалът е от липса на място. Android дава само кода в съобщението. */
internal fun IOException.isNoSpace(): Boolean =
    generateSequence<Throwable>(this) { it.cause }
        .any { failure -> NO_SPACE_CODES.any { it in failure.message.orEmpty() } }

private val NO_SPACE_CODES = listOf("ENOSPC", "EDQUOT")
