package com.p7studio.pixora

import android.os.Handler
import android.os.Looper
import com.p7studio.pixora.engine.ActivityHelper
import com.p7studio.pixora.engine.SyncMethodChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter host for Pixora.
 *
 * Registers the native Focus Room sync bridge (MethodChannel + EventChannel)
 * so the foreground service keeps running with the Flutter engine detached.
 */
class MainActivity : FlutterActivity() {

    private var syncBridge: SyncMethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val bridge = SyncMethodChannel(applicationContext)
        syncBridge = bridge
        bridge.attach(
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL),
            EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL),
        )
    }

    override fun onResume() {
        super.onResume()
        ActivityHelper.current = this
    }

    override fun onPause() {
        if (ActivityHelper.current === this) ActivityHelper.current = null
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        syncBridge?.detach()
        syncBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        private const val METHOD_CHANNEL = "com.pixora/sync"
        private const val EVENT_CHANNEL = "com.pixora/sync/status"

        /** Posts a runnable on the platform main thread. */
        fun runOnUi(block: () -> Unit) {
            if (Looper.myLooper() == Looper.getMainLooper()) block() else {
                Handler(Looper.getMainLooper()).post(block)
            }
        }
    }
}
