package org.example.fanfic

import org.junit.jupiter.api.Test
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class FicbookBrowserProfileTest {
    @Test
    fun `a copied cookie database is deleted even when reading fails`() {
        val db = File.createTempFile("cookies", ".sqlite")
        db.writeBytes(byteArrayOf(1, 2, 3, 4))
        db.deleteOnExit()
        var parent: File? = null
        try {
            FicbookBrowserAuth.withPrivateDatabaseCopy(db) { copy ->
                parent = copy.parentFile
                assertTrue(copy.isFile)
                assertTrue(copy.readBytes().contentEquals(byteArrayOf(1, 2, 3, 4)))
                error("stop")
            }
        } catch (expected: IllegalStateException) {
            assertEquals("stop", expected.message)
        }
        assertFalse(parent!!.exists())
        assertTrue(db.isFile)
    }

}
