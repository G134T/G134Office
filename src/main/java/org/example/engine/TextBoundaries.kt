package org.example.engine

import java.util.regex.Pattern

/** UTF-16 offsets at boundaries of extended Unicode grapheme clusters (UAX #29). */
internal object TextBoundaries {
    private val cluster = Pattern.compile("\\X")

    fun offsets(text: String): IntArray {
        // Common fast path: plain ASCII except CRLF, which forms a single cluster.
        if (text.all { it.code < 128 && it != '\r' }) return IntArray(text.length + 1) { it }
        val matcher = cluster.matcher(text)
        val result = IntArray(text.length + 1)
        var size = 1
        while (matcher.find()) result[size++] = matcher.end()
        return result.copyOf(size)
    }

    fun floor(text: String, offset: Int): Int = floor(offsets(text), offset.coerceIn(0, text.length))

    fun ceil(text: String, offset: Int): Int = ceil(offsets(text), offset.coerceIn(0, text.length))

    fun nearest(text: String, offset: Int): Int {
        val at = offset.coerceIn(0, text.length)
        val boundaries = offsets(text)
        val before = floor(boundaries, at)
        val after = ceil(boundaries, at)
        return if (at - before <= after - at) before else after
    }

    fun previous(text: String, offset: Int): Int {
        val boundaries = offsets(text)
        val index = boundaries.binarySearch(offset.coerceIn(0, text.length))
        val previous = if (index >= 0) index - 1 else -index - 2
        return boundaries[previous.coerceAtLeast(0)]
    }

    fun next(text: String, offset: Int): Int {
        val boundaries = offsets(text)
        val index = boundaries.binarySearch(offset.coerceIn(0, text.length))
        val next = if (index >= 0) index + 1 else -index - 1
        return boundaries[next.coerceAtMost(boundaries.lastIndex)]
    }

    private fun floor(boundaries: IntArray, offset: Int): Int {
        val index = boundaries.binarySearch(offset)
        return boundaries[if (index >= 0) index else -index - 2]
    }

    private fun ceil(boundaries: IntArray, offset: Int): Int {
        val index = boundaries.binarySearch(offset)
        return boundaries[if (index >= 0) index else -index - 1]
    }
}
