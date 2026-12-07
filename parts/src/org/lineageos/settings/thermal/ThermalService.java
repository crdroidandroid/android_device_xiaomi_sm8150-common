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

    // Junction guard. mi_thermald only watches a skin sensor, so the CPU/GPU
    // tsens can pass 85 C long before any profile throttles. Above GUARD_HOT
    // the guard caps gold and prime (harder above GUARD_CRIT), and in the
    // boosted profiles (benchmark, gaming) also drops to the extreme profile,
    // until the hottest zone is back at GUARD_COOL.
    // The prime core's sensor swings by 25 C between two polls under bursty
    // load, so a throttle lasts at least GUARD_HOLD_MS and is lifted only once
    // the zones have stayed at or below GUARD_COOL for GUARD_COOL_MS; without
    // that the guard flipped profiles every half second and never took hold.
    // The same swings are why GUARD_HOT sits well below 85 C: one poll can
    // land 25-30 C higher than the last.
    private static final int GUARD_HOT = 75000;
    private static final int GUARD_CRIT = 80000;
    private static final int GUARD_COOL = 65000;
    private static final int GUARD_WARM = 55000;
    private static final long GUARD_POLL_MS = 500;
    private static final long GUARD_IDLE_POLL_MS = 2000;
    // Profiles alone can't hold the junction: mi_thermald acts on the skin
    // sensor, and the kernel refuses its gold/prime caps on battery while the
    // skin is cool. So the guard also caps gold (cpu4) and prime (cpu7)
    // itself through thermal_message/cpu_guard, a separate QoS request the
    // kernel combines with mi_thermald's. It runs in every profile: the
    // normal profile reached 85 C under AnTuTu too.
    private static final String CPU_GUARD = "/sys/class/thermal/thermal_message/cpu_guard";
    private static final int[] GUARD_CPUS = { 4, 7 };
    // Cap ladder, one step per decision. A hot reading enters at 1.71 GHz
    // (holds a 4-core burst near 57 C), 80 C goes straight to 1.29 GHz, and
    // a throttle that stays hot steps further down. Release is one step at a
    // time: lifting a 1.71 GHz cap in one go put the prime back at 2.84 GHz
    // and the zones went 52 -> 82 C within two seconds.
    private static final int CAP_NONE = 9999999;
    private static final int[] CAPS = { CAP_NONE, 2016000, 1708800, 1286400 };
    private static final int LEVEL_HOT = 2;
    private static final int LEVEL_CRIT = 3;
    private static final long GUARD_STEP_MS = 2000;
    private static final long GUARD_AFTER_MS = 60000;
    private static final long GUARD_HOLD_MS = 10000;
    private static final long GUARD_COOL_MS = 5000;

    private String mPreviousApp;
    private int mState = ThermalUtils.STATE_DEFAULT;
    private boolean mThrottled;
    private int mLevel;
    private long mHotAt;
    private long mChangedAt;
    private long mReleasedAt = -GUARD_AFTER_MS;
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
            final int max = readMaxZoneTemp();
            final long now = SystemClock.uptimeMillis();
            // Lifting the last step needs the zones cooler: at 2.02 GHz a
            // 4-core load sits near 60 C, and lifting from there sent the
            // zones to 80 C in two seconds.
            final int cool = mLevel == 1 ? GUARD_WARM : GUARD_COOL;
            if (max > cool) {
                mCoolSince = 0;
            } else if (mCoolSince == 0) {
                mCoolSince = now;
            }
            if (max >= GUARD_HOT) {
                int level = mLevel;
                if (max >= GUARD_CRIT) {
                    level = Math.max(level, LEVEL_CRIT);
                } else if (level < LEVEL_HOT) {
                    level = LEVEL_HOT;
                } else if (now - mChangedAt >= GUARD_STEP_MS) {
                    // Still hot after a step: go one lower.
                    level = Math.min(level + 1, LEVEL_CRIT);
                }
                if (!mThrottled) {
                    mThrottled = true;
                    if (ThermalUtils.isBoosted(mState)) {
                        ThermalUtils.writeSconfig(ThermalUtils.THERMAL_STATE_EXTREME);
                    }
                }
                if (level != mLevel) {
                    setLevel(level, now);
                    Log.i(TAG, "guard: " + max + " mC, capping gold/prime to " + CAPS[level]);
                }
                mHotAt = now;
            } else if (mThrottled && now - mHotAt >= GUARD_HOLD_MS
                    && now - mChangedAt >= GUARD_HOLD_MS
                    && mCoolSince != 0 && now - mCoolSince >= GUARD_COOL_MS) {
                setLevel(mLevel - 1, now);
                mReleasedAt = now;
                if (mLevel == 0) {
                    mThrottled = false;
                    final String sconfig = ThermalUtils.sconfigForState(mState);
                    ThermalUtils.writeSconfig(sconfig);
                    Log.i(TAG, "guard: " + max + " mC, caps lifted, sconfig " + sconfig);
                } else {
                    Log.i(TAG, "guard: " + max + " mC, easing gold/prime to " + CAPS[mLevel]);
                }
            }
            final boolean watch = mThrottled || max >= GUARD_WARM
                    || now - mReleasedAt < GUARD_AFTER_MS;
            mGuardHandler.postDelayed(this, watch ? GUARD_POLL_MS : GUARD_IDLE_POLL_MS);
        }
    };

    private void setLevel(int level, long now) {
        mLevel = level;
        mChangedAt = now;
        setCap(CAPS[level]);
    }

    private void setCap(int cap) {
        for (int cpu : GUARD_CPUS) {
            FileUtils.writeLine(CPU_GUARD, "cpu" + cpu + " " + cap);
        }
    }

    @Override
    public void onCreate() {
        if (DEBUG) Log.d(TAG, "Creating service");
        mThermalUtils = new ThermalUtils(this);
        findZones();
        mGuardThread = new HandlerThread(TAG);
        mGuardThread.start();
        mGuardHandler = new Handler(mGuardThread.getLooper());
        mGuardHandler.post(() -> {
            // A previous instance may have died with a cap in force.
            setCap(CAP_NONE);
            applyState(ThermalUtils.STATE_DEFAULT);
        });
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
        mGuardHandler.post(() -> setCap(CAP_NONE));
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
        // A cap in force stays until the zones cool, whatever app comes up.
        ThermalUtils.writeSconfig(mThrottled && ThermalUtils.isBoosted(state)
                ? ThermalUtils.THERMAL_STATE_EXTREME
                : ThermalUtils.sconfigForState(state));
        mGuardHandler.post(mGuard);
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
