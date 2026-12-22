/*
 * SPDX-FileCopyrightText: 2026 kondors1995
 * SPDX-License-Identifier: Apache-2.0
 */

package org.lineageos.settings.sound;

import android.os.Bundle;

import com.android.settingslib.collapsingtoolbar.CollapsingToolbarBaseActivity;

public class HifiSettingsActivity extends CollapsingToolbarBaseActivity {

    private static final String TAG_HIFI = "hifi";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getFragmentManager()
                .beginTransaction()
                .replace(com.android.settingslib.collapsingtoolbar.R.id.content_frame,
                        new HifiSettingsFragment(), TAG_HIFI)
                .commit();
    }
}
