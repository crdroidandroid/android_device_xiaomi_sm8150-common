/*
 * SPDX-FileCopyrightText: 2026 kondors1995
 * SPDX-License-Identifier: Apache-2.0
 */

package org.lineageos.settings.sound;

import android.content.Context;
import android.media.AudioManager;
import android.provider.Settings;

public final class HifiUtils {

    // Global: the HAL has one mode for all users.
    private static final String HPH_HIFI_MODE = "hph_hifi_mode";

    private HifiUtils() {}

    /** Re-applies the saved state after boot and whenever the audio server restarts. */
    public static void start(Context context) {
        context.getSystemService(AudioManager.class).setAudioServerStateCallback(
                context.getMainExecutor(), new AudioManager.AudioServerStateCallback() {
                    @Override
                    public void onAudioServerUp() {
                        restore(context);
                    }
                });
        restore(context);
    }

    private static void restore(Context context) {
        if (isEnabled(context)) {
            apply(context, true);
        }
    }

    static boolean isEnabled(Context context) {
        return Settings.Global.getInt(context.getContentResolver(), HPH_HIFI_MODE, 0) != 0;
    }

    static void setEnabled(Context context, boolean enabled) {
        Settings.Global.putInt(context.getContentResolver(), HPH_HIFI_MODE, enabled ? 1 : 0);
        apply(context, enabled);
    }

    private static void apply(Context context, boolean enabled) {
        context.getSystemService(AudioManager.class)
                .setParameters(HPH_HIFI_MODE + "=" + (enabled ? "on" : "off"));
    }
}
