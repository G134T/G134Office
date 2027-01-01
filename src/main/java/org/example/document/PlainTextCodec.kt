package org.example.document

import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets
import java.nio.file.Files

/** Decode Windows text documents without leaking carriage returns into layout.
 * Existing encoding/BOM and dominant line endings are preserved on save. */
internal object PlainTextCodec {
    private data class Encoding(val charset: Charset, val bom: ByteArray = byteArrayOf())
    private val utf8 = Encoding(StandardCharsets.UTF_8)
    private val utf8Bom = Encoding(StandardCharsets.UTF_8, byteArrayOf(-17, -69, -65))
    private val utf16le = Encoding(StandardCharsets.UTF_16LE, byteArrayOf(-1, -2))
    private val utf16be = Encoding(StandardCharsets.UTF_16BE, byteArrayOf(-2, -1))
    private val windows1251 = Encoding(Charset.forName("windows-1251"))

    private fun startsWith(bytes: ByteArray, prefix: ByteArray): Boolean =
        bytes.size >= prefix.size && prefix.indices.all { bytes[it] == prefix[it] }

    private fun encoding(bytes: ByteArray): Encoding {
        for (candidate in listOf(utf8Bom, utf16le, utf16be)) {
            if (startsWith(bytes, candidate.bom)) return candidate
        }
        // Some Windows editors write UTF-16 without a BOM. Infer it only from a strong
        // alternating-zero pattern (otherwise UTF-8/legacy detection is safer).
        if (bytes.size >= 4 && bytes.size % 2 == 0) {
            val pairs = minOf(bytes.size / 2, 4096)
            var evenZeros = 0
            var oddZeros = 0
            for (i in 0 until pairs) {
                if (bytes[2 * i] == 0.toByte()) evenZeros++
                if (bytes[2 * i + 1] == 0.toByte()) oddZeros++
            }
            if (oddZeros * 2 >= pairs && evenZeros * 10 < pairs) return Encoding(StandardCharsets.UTF_16LE)
            if (evenZeros * 2 >= pairs && oddZeros * 10 < pairs) return Encoding(StandardCharsets.UTF_16BE)
        }
        val valid = runCatching {
            StandardCharsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(bytes))
        }.isSuccess
        return if (valid) utf8 else windows1251
    }

    private fun decode(bytes: ByteArray, encoding: Encoding): String =
        String(bytes, encoding.bom.size, bytes.size - encoding.bom.size, encoding.charset)

    fun normalize(text: String): String = text.replace("\r\n", "\n").replace('\r', '\n')

    fun read(file: File): String {
        val bytes = Files.readAllBytes(file.toPath())
        return normalize(decode(bytes, encoding(bytes)))
    }

    fun write(target: File, text: String, previous: File?) {
        val old = previous?.takeIf { it.isFile }?.readBytes()
        val encoding = old?.let(::encoding) ?: utf8
        val oldText = old?.let { decode(it, encoding) }.orEmpty()
        val crlf = Regex("\\r\\n").findAll(oldText).count()
        val lf = oldText.count { it == '\n' } - crlf
        val cr = oldText.count { it == '\r' } - crlf
        val separator = when {
            crlf > 0 && crlf >= lf && crlf >= cr -> "\r\n"
            cr > lf && cr > 0 -> "\r"
            else -> "\n"
        }
        val output = normalize(text).replace("\n", separator)
        // Do not silently replace unrepresentable characters in a legacy document.
        // Leave the original intact; a new UTF-8 copy can be saved using Save As.
        if (!encoding.charset.newEncoder().canEncode(output)) {
            throw IllegalArgumentException("Кодировка исходного файла не поддерживает новые символы. Сохрани как новый UTF-8 файл.")
        }
        Files.newOutputStream(target.toPath()).use {
            it.write(encoding.bom)
            it.write(output.toByteArray(encoding.charset))
        }
    }
}
