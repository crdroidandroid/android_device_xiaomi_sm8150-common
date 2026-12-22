/*
 * SPDX-FileCopyrightText: 2026 kondors1995
 * SPDX-License-Identifier: Apache-2.0
 */

package org.lineageos.settings.sound;

import android.os.Bundle;

import androidx.preference.PreferenceFragment;
import androidx.preference.SwitchPreferenceCompat;

import org.lineageos.settings.R;

public class HifiSettingsFragment extends PreferenceFragment {

    private SwitchPreferenceCompat mHifi;

    @Override
    public void onCreatePreferences(Bundle savedInstanceState, String rootKey) {
        addPreferencesFromResource(R.xml.hifi_settings);
        mHifi = findPreference("hifi_mode");
        mHifi.setOnPreferenceChangeListener((pref, value) -> {
            HifiUtils.setEnabled(getContext(), (Boolean) value);
            return true;
        });
    }

    @Override
    public void onResume() {
        super.onResume();
        mHifi.setChecked(HifiUtils.isEnabled(getContext()));
    }
}
