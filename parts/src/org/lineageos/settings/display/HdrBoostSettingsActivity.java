/*
 * SPDX-FileCopyrightText: 2026 ergdevops
 * SPDX-License-Identifier: Apache-2.0
 */

package org.lineageos.settings.display;

import android.os.Bundle;

import com.android.settingslib.collapsingtoolbar.CollapsingToolbarBaseActivity;

public class HdrBoostSettingsActivity extends CollapsingToolbarBaseActivity {

    private static final String TAG_HDR_BOOST = "hdr_boost";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getFragmentManager()
                .beginTransaction()
                .replace(com.android.settingslib.collapsingtoolbar.R.id.content_frame,
                        new HdrBoostSettingsFragment(), TAG_HDR_BOOST)
                .commit();
    }
}
