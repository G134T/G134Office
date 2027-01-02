package org.example;

/** A Store-only resource is compiled into the MSIX Full payload, never the ordinary build. */
public final class DistributionChannel {
    private DistributionChannel() {}

    public static boolean isMicrosoftStore() {
        return DistributionChannel.class.getResource("/META-INF/g134office-store") != null;
    }
}
