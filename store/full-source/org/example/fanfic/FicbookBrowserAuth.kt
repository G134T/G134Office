package org.example.fanfic

/** Store builds never read profiles or cookies from other applications. */
object FicbookBrowserAuth {
    fun discover(): List<BrowserSession> = emptyList()

    // Keep the metadata helpers available to the shared test suite.
    fun chromeExpiryToEpoch(expiresUtc: Long): Long? {
        if (expiresUtc <= 0L) return null
        return (expiresUtc / 1_000_000L - 11644473600L).takeIf { it > 0 }
    }

    fun isFicbookHost(host: String): Boolean =
        host.trimStart('.').equals("ficbook.net", true) || host.trimStart('.').endsWith(".ficbook.net", true)
}
