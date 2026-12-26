package com.example.intertaxi

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "intertaxi/phone")
            .setMethodCallHandler { call, result ->
                if (call.method == "dial") {
                    result.success(openDialer(call.arguments as? String ?: ""))
                } else {
                    result.notImplemented()
                }
            }
    }

    // ACTION_DIAL only opens the call app with the number typed in, so it
    // needs no permission; the user presses the call button.
    private fun openDialer(number: String): Boolean {
        if (number.isEmpty()) return false
        return try {
            startActivity(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", number, null)))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
