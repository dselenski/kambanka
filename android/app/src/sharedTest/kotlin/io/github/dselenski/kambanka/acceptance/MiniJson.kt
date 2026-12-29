package io.github.dselenski.kambanka.acceptance

/** Малък четец и писач на JSON само за тестовете: вграденият в Android не работи на компютъра. */
object MiniJson {
    fun parse(text: String): Any? {
        val reader = Reader(text)
        val value = reader.value()
        reader.end()
        return value
    }

    fun write(value: Any?): String =
        when (value) {
            null -> "null"
            is String -> quote(value)
            is Number, is Boolean -> value.toString()
            is Map<*, *> -> value.entries.joinToString(",", "{", "}") { quote(it.key as String) + ":" + write(it.value) }
            is List<*> -> value.joinToString(",", "[", "]") { write(it) }
            else -> error("Непозната стойност: ${value::class.java}")
        }

    private fun quote(text: String): String =
        buildString {
            append('"')
            for (char in text) {
                when {
                    char == '"' || char == '\\' -> append('\\').append(char)
                    char < ' ' -> append("\\u%04x".format(char.code))
                    else -> append(char)
                }
            }
            append('"')
        }

    private class Reader(
        private val text: String,
    ) {
        private var at = 0

        fun value(): Any? {
            skip()
            return when (val char = text[at]) {
                '{' -> map()
                '[' -> list()
                '"' -> string()
                't' -> word("true", true)
                'f' -> word("false", false)
                'n' -> word("null", null)
                else -> if (char == '-' || char.isDigit()) number() else fail()
            }
        }

        fun end() {
            skip()
            if (at != text.length) fail()
        }

        private fun map(): Map<String, Any?> {
            val result = LinkedHashMap<String, Any?>()
            at++
            skip()
            if (text[at] == '}') return result.also { at++ }
            while (true) {
                skip()
                val key = string()
                skip()
                expect(':')
                result[key] = value()
                skip()
                if (text[at] == ',') at++ else break
            }
            expect('}')
            return result
        }

        private fun list(): List<Any?> {
            val result = ArrayList<Any?>()
            at++
            skip()
            if (text[at] == ']') return result.also { at++ }
            while (true) {
                result.add(value())
                skip()
                if (text[at] == ',') at++ else break
            }
            expect(']')
            return result
        }

        private fun string(): String {
            expect('"')
            val result = StringBuilder()
            while (text[at] != '"') {
                if (text[at] == '\\') {
                    at++
                    when (val escaped = text[at]) {
                        'n' -> result.append('\n')
                        't' -> result.append('\t')
                        'r' -> result.append('\r')
                        'b' -> result.append('\b')
                        'f' -> result.append('\u000C')
                        'u' -> {
                            result.append(text.substring(at + 1, at + 5).toInt(16).toChar())
                            at += 4
                        }
                        else -> result.append(escaped)
                    }
                } else {
                    result.append(text[at])
                }
                at++
            }
            at++
            return result.toString()
        }

        private fun number(): Long {
            val start = at
            while (at < text.length && (text[at] == '-' || text[at].isDigit())) at++
            return text.substring(start, at).toLong()
        }

        private fun word(
            word: String,
            value: Any?,
        ): Any? {
            if (!text.startsWith(word, at)) fail()
            at += word.length
            return value
        }

        private fun expect(char: Char) {
            if (text[at] != char) fail()
            at++
        }

        private fun skip() {
            while (at < text.length && text[at].isWhitespace()) at++
        }

        private fun fail(): Nothing = error("Невалиден JSON на място $at.")
    }
}

@Suppress("UNCHECKED_CAST")
internal fun node(value: Any?): Map<String, Any?> = value as Map<String, Any?>

internal fun nodes(value: Any?): List<Map<String, Any?>> = (value as List<*>? ?: emptyList<Any?>()).map(::node)
