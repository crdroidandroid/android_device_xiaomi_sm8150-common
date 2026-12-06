/*
 * Copyright (C) 2020 The LineageOS Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package org.lineageos.settings.thermal;

import android.app.ActivityTaskManager;
import android.app.ActivityTaskManager.RootTaskInfo;
import android.app.IActivityTaskManager;
import android.app.Service;
import android.app.TaskStackListener;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.RemoteException;
import android.os.SystemClock;
import android.util.Log;

import org.lineageos.settings.utils.FileUtils;

import java.io.File;
import java.util.ArrayList;
import java.util.List;

public class ThermalService extends Service {

    private static final String TAG = "ThermalService";
    private static final boolean DEBUG = false;

    // Junction guard for the profiles that lift the CPU caps (benchmark, gaming).
    // mi_thermald only watches a skin sensor, so the CPU/GPU tsens can pass 85 C
    // long before those profiles throttle. Above GUARD_HOT the guard drops to the
    // extreme profile until the hottest zone is back at GUARD_COOL.
    // The prime core's sensor swings by 25 C between two polls under bursty
    // load, so a throttle lasts at least GUARD_HOLD_MS and is lifted only once
    // the zones have stayed at or below GUARD_COOL for GUARD_COOL_MS; without
    // that the guard flipped profiles every half second and never took hold.
    // The same swings are why GUARD_HOT sits well below 85 C: one poll can
    // land 25-30 C higher than the last.
    private static final int GUARD_HOT = 75000;
    private static final int GUARD_COOL = 65000;
    private static final long GUARD_POLL_MS = 500;
    private static final long GUARD_HOLD_MS = 10000;
    private static final long GUARD_COOL_MS = 5000;

    private String mPreviousApp;
    private int mState = ThermalUtils.STATE_DEFAULT;
    private boolean mThrottled;
    private long mThrottledAt;
    private long mCoolSince;
    private ThermalUtils mThermalUtils;
    private final List<String> mZones = new ArrayList<>();

    private IActivityTaskManager mActivityTaskManager;
    private HandlerThread mGuardThread;
    private Handler mGuardHandler;

    private BroadcastReceiver mIntentReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (Intent.ACTION_SCREEN_OFF.equals(intent.getAction())) {
                mGuardHandler.post(() -> applyState(ThermalUtils.STATE_DEFAULT));
                mPreviousApp = "";
            } else {
                mPreviousApp = "";
                updateForegroundApp();
            }
        }
    };

    private final Runnable mGuard = new Runnable() {
        @Override
        public void run() {
            if (!ThermalUtils.isBoosted(mState)) {
                return;
            }
            final int max = readMaxZoneTemp();
            final long now = SystemClock.uptimeMillis();
            if (max > GUARD_COOL) {
                mCoolSince = 0;
            } else if (mCoolSince == 0) {
                mCoolSince = now;
            }
            if (!mThrottled && max >= GUARD_HOT) {
                mThrottled = true;
                mThrottledAt = now;
                ThermalUtils.writeSconfig(ThermalUtils.THERMAL_STATE_EXTREME);
                Log.i(TAG, "guard: " + max + " mC, throttling to sconfig "
                        + ThermalUtils.THERMAL_STATE_EXTREME);
            } else if (mThrottled && now - mThrottledAt >= GUARD_HOLD_MS
                    && mCoolSince != 0 && now - mCoolSince >= GUARD_COOL_MS) {
                mThrottled = false;
                final String sconfig = ThermalUtils.sconfigForState(mState);
                ThermalUtils.writeSconfig(sconfig);
                Log.i(TAG, "guard: " + max + " mC, back to sconfig " + sconfig);
            }
            mGuardHandler.postDelayed(this, GUARD_POLL_MS);
        }
    };

    @Override
    public void onCreate() {
        if (DEBUG) Log.d(TAG, "Creating service");
        mThermalUtils = new ThermalUtils(this);
        findZones();
        mGuardThread = new HandlerThread(TAG);
        mGuardThread.start();
        mGuardHandler = new Handler(mGuardThread.getLooper());
        mGuardHandler.post(() -> applyState(ThermalUtils.STATE_DEFAULT));
        try {
            mActivityTaskManager = ActivityTaskManager.getService();
            mActivityTaskManager.registerTaskStackListener(mTaskListener);
        } catch (RemoteException e) {
            // Do nothing
        }
        registerReceiver();
        super.onCreate();
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (DEBUG) Log.d(TAG, "Starting service");
        return START_STICKY;
    }

    @Override
    public void onDestroy() {
        // Never leave a boosted profile behind.
        try {
            mActivityTaskManager.unregisterTaskStackListener(mTaskListener);
        } catch (Exception e) {
            // Do nothing
        }
        unregisterReceiver(mIntentReceiver);
        mGuardHandler.removeCallbacksAndMessages(null);
        mGuardThread.quitSafely();
        mThermalUtils.setDefaultThermalProfile();
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    private void registerReceiver() {
        IntentFilter filter = new IntentFilter();
        filter.addAction(Intent.ACTION_SCREEN_OFF);
        filter.addAction(Intent.ACTION_SCREEN_ON);
        this.registerReceiver(mIntentReceiver, filter);
    }

    private void findZones() {
        File[] zones = new File("/sys/class/thermal").listFiles(
                (dir, name) -> name.startsWith("thermal_zone"));
        if (zones == null) return;
        for (File zone : zones) {
            String type = FileUtils.readOneLine(zone.getPath() + "/type");
            if (type == null) continue;
            if ((type.startsWith("cpu-") || type.startsWith("gpuss-")) && type.endsWith("-usr")) {
                mZones.add(zone.getPath() + "/temp");
            }
        }
        Log.i(TAG, "guard watches " + mZones.size() + " zones");
    }

    private int readMaxZoneTemp() {
        int max = Integer.MIN_VALUE;
        for (String path : mZones) {
            String line = FileUtils.readOneLine(path);
            if (line == null) continue;
            try {
                max = Math.max(max, Integer.parseInt(line.trim()));
            } catch (NumberFormatException e) {
                // Skip a zone that is momentarily unreadable.
            }
        }
        // No readable zone: treat as hot so a boosted profile can't run blind.
        return max == Integer.MIN_VALUE ? GUARD_HOT : max;
    }

    // Runs on the guard thread so profile switches and guard decisions never race.
    private void applyState(int state) {
        mGuardHandler.removeCallbacks(mGuard);
        mState = state;
        mThrottled = false;
        mCoolSince = 0;
        ThermalUtils.writeSconfig(ThermalUtils.sconfigForState(state));
        if (ThermalUtils.isBoosted(state)) {
            mGuardHandler.post(mGuard);
        }
    }

    private void updateForegroundApp() {
        try {
            final RootTaskInfo info = mActivityTaskManager.getFocusedRootTaskInfo();
            if (info == null || info.topActivity == null) {
                return;
            }

            String foregroundApp = info.topActivity.getPackageName();
            if (!foregroundApp.equals(mPreviousApp)) {
                final int state = mThermalUtils.getStateForPackage(foregroundApp);
                mPreviousApp = foregroundApp;
                if (DEBUG) Log.d(TAG, foregroundApp + " -> state " + state);
                mGuardHandler.post(() -> {
                    if (state != mState || ThermalUtils.isBoosted(state) != mThrottled) {
                        applyState(state);
                    }
                });
            }
        } catch (Exception e) {
            // Do nothing
        }
    }

    private final TaskStackListener mTaskListener = new TaskStackListener() {
        @Override
        public void onTaskStackChanged() {
            updateForegroundApp();
        }
    };
}
