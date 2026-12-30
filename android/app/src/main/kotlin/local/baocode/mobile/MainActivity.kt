package local.baocode.mobile

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var platformBridge: PlatformBridge? = null
    private var pendingIncomingIntent: Intent? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (isIncomingFileIntent(intent)) {
            pendingIncomingIntent = intent
            platformBridge?.handleIncomingIntent(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isIncomingFileIntent(intent)) {
            if (platformBridge != null) {
                platformBridge?.handleIncomingIntent(intent)
            } else {
                pendingIncomingIntent = intent
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        platformBridge?.close()
        val bridge = PlatformBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        platformBridge = bridge
        pendingIncomingIntent?.let {
            pendingIncomingIntent = null
            bridge.handleIncomingIntent(it)
        }
    }

    private fun isIncomingFileIntent(intent: Intent?): Boolean {
        val action = intent?.action ?: return false
        return action == Intent.ACTION_VIEW || action == Intent.ACTION_SEND
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (platformBridge?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (platformBridge?.onRequestPermissionsResult(requestCode) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onDestroy() {
        platformBridge?.close()
        platformBridge = null
        super.onDestroy()
    }
}
