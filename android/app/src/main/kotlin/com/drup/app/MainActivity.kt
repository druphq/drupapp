package com.drup.app

import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.graphics.Rect
import android.os.PowerManager
import android.telecom.CallAudioState
import com.cloudwebrtc.webrtc.audio.AudioSwitchManager
import com.hiennv.flutter_callkit_incoming.CallkitConnection
import com.hiennv.flutter_callkit_incoming.CallkitNotificationService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    /**
     * True while an in app call is connecting or connected (spec 0009, AC-19). The call
     * plugin's ongoing call service outlives the app on purpose, so when the app is
     * swiped away mid call it is stopped here, and the next launch ends the call on the
     * server (reason dropped).
     */
    private var callLive = false

    companion object {
        /** The current engine's channel; the audio focus listener outlives activities. */
        private var callChannel: MethodChannel? = null
        private var liveForFocus = false

        /** Turns the screen off while the phone is at the ear; outlives activities. */
        private var nearEarLock: PowerManager.WakeLock? = null

        /** The caller's ringback while the other phone rings; outlives activities. */
        private var ringback: MediaPlayer? = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Areas where Android's edge swipe (Back) must not start, such as the chat's
        // voice note mic, which sits in the right edge strip and is held and slid left
        // to cancel (drupapp spec 0012, AC-15). Rects come as [left, top, right, bottom]
        // in physical pixels; an empty list clears them. Android 10 and newer.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "drup/gesture_exclusion")
            .setMethodCallHandler { call, result ->
                if (call.method != "set") return@setMethodCallHandler result.notImplemented()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val rects = (call.arguments as? List<*>).orEmpty().mapNotNull { item ->
                        val r = (item as? List<*>)?.map { (it as? Number)?.toInt() ?: 0 }
                        if (r == null || r.size != 4) null else Rect(r[0], r[1], r[2], r[3])
                    }
                    window.decorView.systemGestureExclusionRects = rects
                }
                result.success(null)
            }
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "drup/call_task")
        callChannel = channel
        // flutter_webrtc takes the audio focus for a call but keeps focus changes to
        // itself; forward them so the app can show "On hold" when a normal phone call
        // takes the audio, and carry on when it comes back (spec 0009, AC-19). Set
        // before the first call, since the audio switch keeps the listener it starts with.
        AudioSwitchManager.instance?.audioFocusChangeListener =
            AudioManager.OnAudioFocusChangeListener { change ->
                if (!liveForFocus) return@OnAudioFocusChangeListener
                when (change) {
                    AudioManager.AUDIOFOCUS_LOSS,
                    AudioManager.AUDIOFOCUS_LOSS_TRANSIENT ->
                        callChannel?.invokeMethod("holdChanged", true)
                    AudioManager.AUDIOFOCUS_GAIN ->
                        callChannel?.invokeMethod("holdChanged", false)
                }
            }
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setLive" -> {
                        callLive = call.arguments as? Boolean ?: false
                        liveForFocus = callLive
                        result.success(null)
                    }
                    // A car or headset is connected, read from the audio system so it
                    // works before the Bluetooth permission is granted (spec 0009, AC-15).
                    "hasBluetoothAudio" -> result.success(hasBluetoothAudio())
                    // Like a phone call: the screen goes dark at the ear so a cheek can't
                    // press anything, and lights up when the phone comes away (spec 0009, AC-15).
                    // "ring ring … ring ring" for the caller while the other phone
                    // rings (spec 0009, AC-6).
                    "setRingback" -> {
                        setRingback(call.arguments as? Boolean ?: false)
                        result.success(null)
                    }
                    "setScreenOffNearEar" -> {
                        setScreenOffNearEar(call.arguments as? Boolean ?: false)
                        result.success(null)
                    }
                    // Android's call system owns the audio route of a call it hosts and
                    // ignores the app's own speaker switch, so the route goes through the
                    // call's Connection (spec 0009, AC-15).
                    "setCallRoute" -> {
                        val callId = call.argument<String>("callId") ?: ""
                        val route = call.argument<String>("route") ?: ""
                        result.success(setCallRoute(callId, route))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun setRingback(on: Boolean) {
        ringback?.run {
            try {
                stop()
            } catch (_: IllegalStateException) {
            }
            release()
        }
        ringback = null
        if (!on) return
        // Played like the network's own ringback: on the call's audio path (the
        // earpiece during a call, unless Speaker or Bluetooth is picked).
        ringback = MediaPlayer.create(
            applicationContext,
            R.raw.drup_ringback,
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION_SIGNALLING)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
            0,
        )?.apply {
            isLooping = true
            start()
        }
    }

    private fun setScreenOffNearEar(on: Boolean) {
        val held = nearEarLock
        if (!on) {
            // Keep the screen dark until the phone leaves the face.
            if (held?.isHeld == true) held.release(PowerManager.RELEASE_FLAG_WAIT_FOR_NO_PROXIMITY)
            nearEarLock = null
            return
        }
        if (held?.isHeld == true) return
        val power = applicationContext.getSystemService(POWER_SERVICE) as PowerManager
        if (!power.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)) return
        nearEarLock = power.newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "drup:call-near-ear")
            .apply {
                setReferenceCounted(false)
                // A call lasts at most 2 hours (spec 0009); never hold it past that.
                acquire(2 * 60 * 60 * 1000L)
            }
    }

    @Suppress("DEPRECATION")
    private fun setCallRoute(callId: String, route: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val connection = CallkitConnection.find(callId) ?: return false
        connection.setAudioRoute(
            when (route) {
                "speaker" -> CallAudioState.ROUTE_SPEAKER
                "bluetooth" -> CallAudioState.ROUTE_BLUETOOTH
                "wired-headset" -> CallAudioState.ROUTE_WIRED_HEADSET
                else -> CallAudioState.ROUTE_EARPIECE
            }
        )
        return true
    }

    private fun hasBluetoothAudio(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
        val bluetooth = setOf(
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            23, // TYPE_HEARING_AID
            26, // TYPE_BLE_HEADSET
            27, // TYPE_BLE_SPEAKER
        )
        return audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).any { it.type in bluetooth }
    }

    override fun onDestroy() {
        // The ongoing call service keeps the process alive, so swiping the app away
        // destroys this activity while the service would carry on alone.
        if (callLive && isFinishing && !isChangingConfigurations) {
            setScreenOffNearEar(false)
            setRingback(false)
            CallkitNotificationService.stopService(applicationContext)
        }
        super.onDestroy()
    }
}
