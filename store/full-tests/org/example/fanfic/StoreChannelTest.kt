package org.example.fanfic

import org.example.DistributionChannel
import org.junit.jupiter.api.Test
import kotlin.test.assertTrue

class StoreChannelTest {
    @Test fun `store payload disables importing external browser sessions`() {
        assertTrue(DistributionChannel.isMicrosoftStore())
        assertTrue(FicbookBrowserAuth.discover().isEmpty())
    }
}
