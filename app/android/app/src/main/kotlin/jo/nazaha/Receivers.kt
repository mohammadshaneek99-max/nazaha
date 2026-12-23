package jo.nazaha

import android.app.admin.DeviceAdminReceiver
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Settings
import org.json.JSONObject

private val BOOT_ACTIONS = setOf(
    Intent.ACTION_BOOT_COMPLETED,
    Intent.ACTION_LOCKED_BOOT_COMPLETED,
    Intent.ACTION_MY_PACKAGE_REPLACED,
    "android.intent.action.QUICKBOOT_POWERON",
)

/** Restores the lock after a reboot during an exam, also before the first unlock. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        // Exported for the system; ignore spoofed broadcasts from other apps.
        if (intent.action !in BOOT_ACTIONS) return
        val store = LockStore(ctx)
        if (!store.locked) return
        if (!store.isActive()) {
            // The exam ended while the device was off.
            store.clearLock()
            Dnd.restore(ctx, store)
            store.addEvent("lock_ended", Util.battery(ctx))
            return
        }
        if (isNewReboot(ctx, store, intent.action)) {
            store.addEvent("boot_locked", Util.battery(ctx), JSONObject().put("action", intent.action))
        }
        LockService.start(ctx)
        Util.bringToFront(ctx)
    }

    /** An app update is no reboot, and BOOT_COMPLETED follows the LOCKED_BOOT_COMPLETED of the same one. */
    private fun isNewReboot(ctx: Context, store: LockStore, action: String?): Boolean {
        if (action == Intent.ACTION_MY_PACKAGE_REPLACED) return false
        val boot = Settings.Global.getInt(ctx.contentResolver, Settings.Global.BOOT_COUNT, 0)
        if (action == Intent.ACTION_BOOT_COMPLETED && boot != 0 && boot == store.reportedBoot) return false
        store.reportedBoot = boot
        return true
    }
}

/** Device admin: blocks uninstalling the app while it is active. */
class NazahaAdminReceiver : DeviceAdminReceiver() {
    override fun onDisableRequested(context: Context, intent: Intent): CharSequence {
        val store = LockStore(context)
        if (store.isActive()) {
            store.addEvent("exit_attempt", Util.battery(context), JSONObject().put("kind", "admin_disable"))
            Util.bringToFront(context)
        }
        return "إلغاء هذا الإذن أثناء الامتحان يظهر للمراقب كتنبيه."
    }
}
