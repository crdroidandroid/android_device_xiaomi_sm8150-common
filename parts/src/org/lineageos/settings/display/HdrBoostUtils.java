/*
 * SPDX-FileCopyrightText: 2026 ergdevops
 * SPDX-License-Identifier: Apache-2.0
 */

package org.lineageos.settings.display;

import android.content.Context;
import android.content.SharedPreferences;
import android.provider.Settings;

import androidx.preference.PreferenceManager;

/**
 * The framework's HDR brightness boost (Settings.Secure.HDR_BRIGHTNESS_ENABLED).
 *
 * Off by default: when HDR video is on screen the framework raises the
 * backlight towards HBM, and on Pixels SurfaceFlinger dims the SDR content
 * around it to compensate. That dimming needs a composer with
 * DisplayBrightnessCommand; the sm8150 composer doesn't have it, so the whole
 * screen just got brighter (Instagram reels).
 */
public final class HdrBoostUtils {

    // Settings.Secure.HDR_BRIGHTNESS_ENABLED (hidden).
    private static final String HDR_BRIGHTNESS_ENABLED = "hdr_brightness_enabled";
    private static final String KEY_DEFAULT_APPLIED = "hdr_boost_default_applied";

    private HdrBoostUtils() {}

    public static boolean isEnabled(Context context) {
        return Settings.Secure.getInt(context.getContentResolver(),
                HDR_BRIGHTNESS_ENABLED, 1) != 0;
    }

    public static void setEnabled(Context context, boolean enabled) {
        Settings.Secure.putInt(context.getContentResolver(),
                HDR_BRIGHTNESS_ENABLED, enabled ? 1 : 0);
    }

    /** Turns the boost off once; later boots keep the user's choice. */
    public static void applyDefault(Context context) {
        SharedPreferences prefs = PreferenceManager.getDefaultSharedPreferences(context);
        if (prefs.getBoolean(KEY_DEFAULT_APPLIED, false)) return;
        setEnabled(context, false);
        prefs.edit().putBoolean(KEY_DEFAULT_APPLIED, true).apply();
    }
}
