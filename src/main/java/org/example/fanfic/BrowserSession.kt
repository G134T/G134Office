package org.example.fanfic

data class BrowserCookie(
    val name: String,
    val value: String,
    val domain: String,
    val path: String,
    val secure: Boolean,
    val httpOnly: Boolean,
    val expiresAtEpochSec: Long? = null
)

data class BrowserSession(
    val browser: String,
    val profile: String,
    val cookies: List<BrowserCookie>,
    val note: String = ""
) {
    fun label(): String {
        val extra = if (note.isBlank()) "" else " — $note"
        return "$browser ($profile): ${cookies.size} cookie$extra"
    }
}
