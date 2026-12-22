package uz.smartinventory.smart_inventory_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * Re-opens the app after an in-app APK update on Android 11 and below.
 *
 * On Android 12+ (API 31+), Background Activity Launch (BAL) restrictions
 * block BroadcastReceivers from calling `startActivity()`, so we avoid
 * triggering silent BAL errors and rely on the system launcher/notification.
 */
class PackageReplacedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) return
        try {
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
                addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            context.startActivity(launchIntent)
        } catch (_: Exception) {
            // Safe fallback if the OEM restricts auto-relaunch.
        }
    }
}
