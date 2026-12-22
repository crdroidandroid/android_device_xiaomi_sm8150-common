/*
 * SPDX-FileCopyrightText: 2026 kondors1995
 * SPDX-License-Identifier: Apache-2.0
 */

package org.lineageos.settings.thermal;

import android.app.ActivityManager;
import android.app.UidObserver;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.hardware.power.IPower;
import android.hardware.power.Mode;
import android.media.AudioManager;
import android.os.Handler;
import android.os.Looper;
import android.os.Parcel;
import android.os.PowerManager;
import android.os.RemoteException;
import android.os.ServiceManager;
import android.os.UserHandle;
import android.util.ArraySet;
import android.util.Log;

import androidx.preference.PreferenceManager;

import java.util.Collections;
import java.util.Set;

/**
 * Three things for the game on top:
 *
 * - The GAME power mode for apps the user picked in settings. GameManagerService only sends it
 *   for apps that declare themselves a game.
 * - If the user turned it on, 30 fps from thermal status SEVERE (49 C skin) until the phone is below MODERATE (44 C). In a
 *   hot room the CPU and GPU limits alone end in dropped frames. 30 because it is the only lower
 *   rate a 60 Hz panel can show evenly.
 * - It tells the audio HAL that a game is running, for the Dolby game mode.
 */
public final class GameMode extends UidObserver
        implements PowerManager.OnThermalStatusChangedListener,
        SharedPreferences.OnSharedPreferenceChangeListener {

    private static final String TAG = "GameMode";
    private static final String KEY_APPS = "game_mode_apps";
    // The switch in game_mode_settings.xml.
    private static final String KEY_CAP_WHEN_HOT = "game_mode_cap_when_hot";
    // SurfaceFlinger: frame rate of one uid. Works without ro.surface_flinger.enable_frame_rate_override.
    private static final int SET_FRAME_RATE_FOR_UID = 1039;
    private static final float CAPPED_FPS = 30f;
    // GameManagerService turns the mode off when its own game leaves; send ours after that.
    private static final long HINT_DELAY_MS = 1000;

    private static GameMode sInstance;

    private final PackageManager mPm;
    private final SharedPreferences mPrefs;
    private final AudioManager mAudioManager;
    private final Handler mHandler = new Handler(Looper.getMainLooper());
    private final Runnable mSendHint = this::sendHint;

    // Main thread only.
    private final Set<Integer> mTopUids = new ArraySet<>();
    private boolean mHot;
    private int mCappedUid = -1;
    private boolean mPickedOnTop;
    private boolean mGameOnTop;
    private boolean mHintSent;
    private boolean mGameRunning;

    private GameMode(Context context) {
        mPm = context.getPackageManager();
        mPrefs = PreferenceManager.getDefaultSharedPreferences(context);
        // Not the shared instance: an AudioManager takes only one audio server callback.
        mAudioManager = new AudioManager(context);
        mAudioManager.setAudioServerStateCallback(context.getMainExecutor(),
                new AudioManager.AudioServerStateCallback() {
                    @Override
                    public void onAudioServerUp() {
                        sendGameRunning();
                    }
                });
    }

    public static void start(Context context) {
        if (sInstance != null) return;
        sInstance = new GameMode(context);
        sInstance.mPrefs.registerOnSharedPreferenceChangeListener(sInstance);
        try {
            ActivityManager.getService().registerUidObserver(sInstance,
                    ActivityManager.UID_OBSERVER_PROCSTATE | ActivityManager.UID_OBSERVER_GONE,
                    ActivityManager.PROCESS_STATE_TOP, null);
        } catch (RemoteException e) {
            Log.e(TAG, "Failed to watch the top app", e);
        }
        context.getSystemService(PowerManager.class)
                .addThermalStatusListener(context.getMainExecutor(), sInstance);
    }

    static GameMode get() {
        return sInstance;
    }

    private boolean isGame(String packageName, int userId) {
        try {
            return mPm.getApplicationInfoAsUser(packageName, 0, userId).category
                    == ApplicationInfo.CATEGORY_GAME;
        } catch (PackageManager.NameNotFoundException e) {
            return false;
        }
    }

    boolean isPicked(String packageName) {
        return mPrefs.getStringSet(KEY_APPS, Collections.emptySet()).contains(packageName);
    }

    void setPicked(String packageName, boolean picked) {
        Set<String> apps = new ArraySet<>(mPrefs.getStringSet(KEY_APPS, Collections.emptySet()));
        if (picked ? !apps.add(packageName) : !apps.remove(packageName)) return;
        mPrefs.edit().putStringSet(KEY_APPS, apps).apply();
    }

    @Override
    public void onSharedPreferenceChanged(SharedPreferences prefs, String key) {
        update();
    }

    @Override
    public void onUidStateChanged(int uid, int procState, long procStateSeq, int capability) {
        setTop(uid, procState == ActivityManager.PROCESS_STATE_TOP);
    }

    @Override
    public void onUidGone(int uid, boolean disabled) {
        setTop(uid, false);
    }

    private void setTop(int uid, boolean top) {
        mHandler.post(() -> {
            if (top ? mTopUids.add(uid) : mTopUids.remove(uid)) update();
        });
    }

    @Override
    public void onThermalStatusChanged(int status) {
        if (status >= PowerManager.THERMAL_STATUS_SEVERE) {
            mHot = true;
        } else if (status < PowerManager.THERMAL_STATUS_MODERATE) {
            mHot = false;
        }
        update();
    }

    private void update() {
        int gameUid = -1;
        mPickedOnTop = false;
        mGameOnTop = false;
        for (int uid : mTopUids) {
            String[] packages = mPm.getPackagesForUid(uid);
            if (packages == null) continue;
            for (String name : packages) {
                if (isGame(name, UserHandle.getUserId(uid))) {
                    mGameOnTop = true;
                } else if (isPicked(name)) {
                    mPickedOnTop = true;
                } else {
                    continue;
                }
                gameUid = uid;
            }
        }
        capFrameRate(mHot && mPrefs.getBoolean(KEY_CAP_WHEN_HOT, false) ? gameUid : -1);
        mHandler.removeCallbacks(mSendHint);
        mHandler.postDelayed(mSendHint, HINT_DELAY_MS);
    }

    private void sendHint() {
        // With a real game on top the mode belongs to GameManagerService.
        if (mPickedOnTop) {
            setGameMode(true);
        } else if (mHintSent && !mGameOnTop) {
            setGameMode(false);
        }
        mHintSent = mPickedOnTop;

        boolean gameRunning = mPickedOnTop || mGameOnTop;
        if (gameRunning != mGameRunning) {
            mGameRunning = gameRunning;
            sendGameRunning();
        }
    }

    private void sendGameRunning() {
        mAudioManager.setParameters("game_running=" + (mGameRunning ? "on" : "off"));
    }

    private static void setGameMode(boolean enabled) {
        IPower power = IPower.Stub.asInterface(
                ServiceManager.checkService(IPower.DESCRIPTOR + "/default"));
        try {
            if (power != null) power.setMode(Mode.GAME, enabled);
        } catch (RemoteException e) {
            Log.e(TAG, "Failed to set the game power mode", e);
        }
    }

    private void capFrameRate(int uid) {
        if (uid == mCappedUid) return;
        if (mCappedUid != -1) setFrameRate(mCappedUid, 0f);
        if (uid != -1) setFrameRate(uid, CAPPED_FPS);
        mCappedUid = uid;
    }

    private static void setFrameRate(int uid, float fps) {
        Parcel data = Parcel.obtain();
        try {
            data.writeInterfaceToken("android.ui.ISurfaceComposer");
            data.writeInt(uid);
            data.writeFloat(fps);
            ServiceManager.getService("SurfaceFlinger")
                    .transact(SET_FRAME_RATE_FOR_UID, data, null, 0);
            Log.i(TAG, "uid " + uid + (fps > 0 ? " capped to " + fps + " fps" : " uncapped"));
        } catch (RemoteException e) {
            Log.e(TAG, "Failed to set the frame rate of uid " + uid, e);
        } finally {
            data.recycle();
        }
    }
}
