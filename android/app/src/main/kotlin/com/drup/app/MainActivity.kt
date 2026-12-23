package com.drup.app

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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "drup/call_task")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setLive" -> {
                        callLive = call.arguments as? Boolean ?: false
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        // The ongoing call service keeps the process alive, so swiping the app away
        // destroys this activity while the service would carry on alone.
        if (callLive && isFinishing && !isChangingConfigurations) {
            CallkitNotificationService.stopService(applicationContext)
        }
        super.onDestroy()
    }
}
