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
    // on a CPU zone the guard caps gold and prime (harder above GUARD_CRIT)
    // until the zones are back at GUARD_COOL; above GPU_HOT on a GPU zone it
    // drops to the extreme profile until the GPU is back at GPU_COOL.
    // The prime core's sensor swings by 25 C between two polls under bursty
    // load, so a throttle lasts at least GUARD_HOLD_MS and is lifted only once
    // the zones have stayed at or below GUARD_COOL for GUARD_COOL_MS; without
    // that the guard flipped profiles every half second and never took hold.
    // The same swings are why GUARD_HOT sits below 85 C: one poll can land
    // 25-30 C higher than the last. At 75/80 C the guard held gold/prime at
    // 1.71-2.02 GHz for whole game matches (CODM lagged in fights), so it
    // trips at 80 C and only caps hard at 88 C, well under the tsens trips.
    private static final int GUARD_HOT = 80000;
    private static final int GUARD_CRIT = 88000;
    private static final int GUARD_COOL = 65000;
    // Easing looks at the mean of the last GUARD_AVG_SAMPLES polls (5 s), not
    // every poll: under a game the zones sit at 66-78 C behind a 1.71 GHz cap
    // with single polls swinging 25 C, so "every poll at or below 65 C" never
    // happened and CODM matches ran capped (46-57 fps) from start to end.
    private static final int GUARD_EASE = 72000;
    // The same swings mean a load that holds the zones at 80-82 C rarely
    // shows GUARD_STEP_MS of polls all at or above GUARD_HOT, so a 5 s mean
    // at or above GUARD_HOT_AVG also steps the cap down.
    private static final int GUARD_HOT_AVG = 78000;
    private static final int GUARD_AVG_SAMPLES = 10;
    private static final int GUARD_WARM = 55000;
    // GPU zones: the only GPU cap at hand is mi_thermald's extreme profile,
    // which also clamps the CPUs, so it is kept for a GPU that is really hot.
    // Uncapped, AnTuTu's 3D test peaked at 80.6 C; tripping extreme at the
    // CPU threshold (75 C) cost about 7% of its GPU score.
    private static final int GPU_HOT = 80000;
    private static final int GPU_COOL = 70000;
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
    // Cap ladder, one step per decision. A hot reading enters at 2.02 GHz,
    // 88 C goes straight to 1.29 GHz, and a throttle steps further down only
    // while the zones stay at or above GUARD_HOT for GUARD_STEP_MS in a row
    // (one 80 C spike under an old cap used to drop it to 1.29 GHz at once).
    // Release is one step at a time: lifting a 1.71 GHz cap in one go put the prime back at 2.84 GHz
    // and the zones went 52 -> 82 C within two seconds.
    private static final int CAP_NONE = 9999999;
    private static final int[] CAPS = { CAP_NONE, 2016000, 1708800, 1286400 };
    private static final int LEVEL_HOT = 1;
    private static final int LEVEL_CRIT = 3;
    private static final long GUARD_STEP_MS = 2000;
    private static final long GUARD_AFTER_MS = 60000;
    private static final long GUARD_HOLD_MS = 10000;
    private static final long GUARD_COOL_MS = 5000;

    private String mPreviousApp;
    private int mState = ThermalUtils.STATE_DEFAULT;
    private boolean mThrottled;
    private boolean mGpuHot;
    private long mGpuHotAt;
    private long mGpuCoolSince;
    private int mLevel;
    private long mHotAt;
    private long mChangedAt;
    private long mReleasedAt = -GUARD_AFTER_MS;
    private long mCoolSince;
    private long mHotSince;
    private final int[] mRecent = new int[GUARD_AVG_SAMPLES];
    private int mRecentCount;
    private int mRecentPos;
    private ThermalUtils mThermalUtils;
    private final List<String> mCpuZones = new ArrayList<>();
    private final List<String> mGpuZones = new ArrayList<>();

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
            final int max = readMaxZoneTemp(mCpuZones, GUARD_HOT);
            final int gpu = readMaxZoneTemp(mGpuZones, 0);
            final long now = SystemClock.uptimeMillis();
            guardGpu(gpu, now);
            // Every step, the last one included, is lifted once the zones
            // have stayed at or below GUARD_COOL, or their 5 s mean at or
            // below GUARD_EASE, for GUARD_COOL_MS. Holding the 2.02 GHz step
            // until 55 C kept it on for whole game matches; a load that heats
            // the zones back past GUARD_HOT is capped again after the hold.
            mRecent[mRecentPos] = max;
            mRecentPos = (mRecentPos + 1) % GUARD_AVG_SAMPLES;
            if (mRecentCount < GUARD_AVG_SAMPLES) mRecentCount++;
            long sum = 0;
            for (int i = 0; i < mRecentCount; i++) sum += mRecent[i];
            final int avg = (int) (sum / mRecentCount);
            final boolean cool = max <= GUARD_COOL
                    || (mRecentCount == GUARD_AVG_SAMPLES && avg <= GUARD_EASE);
            if (!cool) {
                mCoolSince = 0;
            } else if (mCoolSince == 0) {
                mCoolSince = now;
            }
            if (max < GUARD_HOT) {
                mHotSince = 0;
            } else if (mHotSince == 0) {
                mHotSince = now;
            }
            if (max >= GUARD_HOT) {
                int level = mLevel;
                if (max >= GUARD_CRIT) {
                    level = Math.max(level, LEVEL_CRIT);
                } else if (level < LEVEL_HOT) {
                    level = LEVEL_HOT;
                } else if (now - mChangedAt >= GUARD_STEP_MS
                        && (now - mHotSince >= GUARD_STEP_MS
                            || (mRecentCount == GUARD_AVG_SAMPLES
                                && avg >= GUARD_HOT_AVG))) {
                    // Still hot after a step: go one lower.
                    level = Math.min(level + 1, LEVEL_CRIT);
                }
                mThrottled = true;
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
                    Log.i(TAG, "guard: " + max + " mC, caps lifted");
                } else {
                    Log.i(TAG, "guard: " + max + " mC (avg " + avg + "), easing gold/prime to "
                            + CAPS[mLevel]);
                }
            }
            final boolean watch = mThrottled || mGpuHot || max >= GUARD_WARM
                    || gpu >= GUARD_WARM || now - mReleasedAt < GUARD_AFTER_MS;
            mGuardHandler.postDelayed(this, watch ? GUARD_POLL_MS : GUARD_IDLE_POLL_MS);
        }
    };

    private void guardGpu(int gpu, long now) {
        if (gpu > GPU_COOL) {
            mGpuCoolSince = 0;
        } else if (mGpuCoolSince == 0) {
            mGpuCoolSince = now;
        }
        if (gpu >= GPU_HOT) {
            if (!mGpuHot) {
                mGpuHot = true;
                ThermalUtils.writeSconfig(ThermalUtils.THERMAL_STATE_EXTREME);
                Log.i(TAG, "guard: GPU " + gpu + " mC, sconfig "
                        + ThermalUtils.THERMAL_STATE_EXTREME);
            }
            mGpuHotAt = now;
        } else if (mGpuHot && now - mGpuHotAt >= GUARD_HOLD_MS
                && mGpuCoolSince != 0 && now - mGpuCoolSince >= GUARD_COOL_MS) {
            mGpuHot = false;
            final String sconfig = ThermalUtils.sconfigForState(mState);
            ThermalUtils.writeSconfig(sconfig);
            Log.i(TAG, "guard: GPU " + gpu + " mC, back to sconfig " + sconfig);
        }
    }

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
            if (!type.endsWith("-usr")) continue;
            if (type.startsWith("cpu-")) {
                mCpuZones.add(zone.getPath() + "/temp");
            } else if (type.startsWith("gpuss-")) {
                mGpuZones.add(zone.getPath() + "/temp");
            }
        }
        Log.i(TAG, "guard watches " + mCpuZones.size() + " CPU and "
                + mGpuZones.size() + " GPU zones");
    }

    private int readMaxZoneTemp(List<String> zones, int unreadable) {
        int max = Integer.MIN_VALUE;
        for (String path : zones) {
            String line = FileUtils.readOneLine(path);
            if (line == null) continue;
            try {
                max = Math.max(max, Integer.parseInt(line.trim()));
            } catch (NumberFormatException e) {
                // Skip a zone that is momentarily unreadable.
            }
        }
        // No readable CPU zone: treat it as hot so the CPUs can't run blind.
        return max == Integer.MIN_VALUE ? unreadable : max;
    }

    // Runs on the guard thread so profile switches and guard decisions never race.
    private void applyState(int state) {
        mGuardHandler.removeCallbacks(mGuard);
        mState = state;
        // A hot GPU keeps the extreme profile, whatever app comes up; the CPU
        // caps are separate and stay until the zones cool.
        ThermalUtils.writeSconfig(mGpuHot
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
                    if (state != mState) {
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
