/*
 * SPDX-FileCopyrightText: 2026 The LineageOS Project
 * SPDX-License-Identifier: Apache-2.0
 */

package org.lineageos.settings.display;

import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.RemoteException;
import android.os.ServiceManager;
import android.os.ServiceSpecificException;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;
import android.util.Log;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import vendor.lineage.livedisplay.ISunlightEnhancement;

/**
 * Quick settings tile for the panel's high brightness mode, through
 * LiveDisplay's sunlight enhancement. The state is read back from the HAL
 * every time, so the tile follows LiveDisplay's own switch and the kernel,
 * which drops HBM when the screen turns off.
 */
public class HbmTileService extends TileService {

    private static final String TAG = "HbmTileService";

    private final ExecutorService mExecutor = Executors.newSingleThreadExecutor();
    private final Handler mHandler = new Handler(Looper.getMainLooper());

    @Override
    public void onStartListening() {
        super.onStartListening();
        mExecutor.execute(() -> postState(readState()));
    }

    @Override
    public void onClick() {
        super.onClick();
        mExecutor.execute(() -> {
            final ISunlightEnhancement service = getService();
            if (service == null) {
                postState(null);
                return;
            }
            try {
                service.setEnabled(!service.getEnabled());
            } catch (RemoteException | ServiceSpecificException e) {
                Log.e(TAG, "Failed to toggle high brightness mode", e);
            }
            postState(readState());
        });
    }

    @Override
    public void onDestroy() {
        mExecutor.shutdownNow();
        super.onDestroy();
    }

    private static ISunlightEnhancement getService() {
        final IBinder binder =
                ServiceManager.checkService(ISunlightEnhancement.DESCRIPTOR + "/default");
        return binder != null ? ISunlightEnhancement.Stub.asInterface(binder) : null;
    }

    /** Returns the HBM state, or null when the HAL is missing or fails. */
    private static Boolean readState() {
        final ISunlightEnhancement service = getService();
        if (service == null) {
            return null;
        }
        try {
            return service.getEnabled();
        } catch (RemoteException | ServiceSpecificException e) {
            Log.e(TAG, "Failed to read high brightness mode", e);
            return null;
        }
    }

    private void postState(Boolean enabled) {
        mHandler.post(() -> {
            final Tile tile = getQsTile();
            if (tile == null) {
                return;
            }
            if (enabled == null) {
                tile.setState(Tile.STATE_UNAVAILABLE);
            } else {
                tile.setState(enabled ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
            }
            tile.updateTile();
        });
    }
}
