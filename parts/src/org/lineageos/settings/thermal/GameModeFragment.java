/*
 * SPDX-FileCopyrightText: 2026 kondors1995
 * SPDX-License-Identifier: Apache-2.0
 */

package org.lineageos.settings.thermal;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.os.Bundle;

import androidx.preference.PreferenceCategory;
import androidx.preference.PreferenceFragment;
import androidx.preference.SwitchPreferenceCompat;

import org.lineageos.settings.R;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/** A switch for every launchable app. Games the system detects itself are on and locked. */
public class GameModeFragment extends PreferenceFragment {

    @Override
    public void onCreatePreferences(Bundle savedInstanceState, String rootKey) {
        addPreferencesFromResource(R.xml.game_mode_settings);
        Context context = getPreferenceManager().getContext();
        GameMode.start(context.getApplicationContext());
        PreferenceCategory appList = findPreference("game_mode_app_list");
        // Labels and icons of every app take too long for the main thread.
        new Thread(() -> {
            List<SwitchPreferenceCompat> apps = loadApps(context);
            Activity activity = getActivity();
            if (activity == null) return;
            activity.runOnUiThread(() -> apps.forEach(appList::addPreference));
        }).start();
    }

    private static List<SwitchPreferenceCompat> loadApps(Context context) {
        PackageManager pm = context.getPackageManager();
        Map<String, ApplicationInfo> sorted = new TreeMap<>(String.CASE_INSENSITIVE_ORDER);
        for (ResolveInfo info : pm.queryIntentActivities(new Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER), 0)) {
            ApplicationInfo app = info.activityInfo.applicationInfo;
            sorted.put(app.loadLabel(pm) + "\n" + app.packageName, app);
        }
        List<SwitchPreferenceCompat> apps = new ArrayList<>();
        for (ApplicationInfo app : sorted.values()) {
            boolean game = app.category == ApplicationInfo.CATEGORY_GAME;
            SwitchPreferenceCompat pref = new SwitchPreferenceCompat(context);
            pref.setPersistent(false);
            pref.setTitle(app.loadLabel(pm));
            pref.setIcon(app.loadIcon(pm));
            pref.setChecked(game || GameMode.get().isPicked(app.packageName));
            pref.setEnabled(!game);
            if (game) pref.setSummary(R.string.game_mode_automatic);
            pref.setOnPreferenceChangeListener((p, on) -> {
                GameMode.get().setPicked(app.packageName, (Boolean) on);
                return true;
            });
            apps.add(pref);
        }
        return apps;
    }
}
