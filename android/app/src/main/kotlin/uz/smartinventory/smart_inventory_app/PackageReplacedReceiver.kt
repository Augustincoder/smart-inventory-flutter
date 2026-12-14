package uz.smartinventory.smart_inventory_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Re-opens the app after an in-app APK update is installed, so the user lands
 * back in Smart Ombor instead of having to find the launcher icon again.
 */
class PackageReplacedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        try {
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
                addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            context.startActivity(launchIntent)
        } catch (_: Exception) {
            // Some Android versions restrict background activity starts after
            // an update; the user can still open the app normally.
        }
    }
}
