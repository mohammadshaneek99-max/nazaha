package jo.nazaha

import android.app.admin.DeviceAdminReceiver
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import org.json.JSONObject

private val BOOT_ACTIONS = setOf(
    Intent.ACTION_BOOT_COMPLETED,
    Intent.ACTION_LOCKED_BOOT_COMPLETED,
    Intent.ACTION_MY_PACKAGE_REPLACED,
    "android.intent.action.QUICKBOOT_POWERON",
)
private val SHUTDOWN_ACTIONS = setOf(Intent.ACTION_SHUTDOWN, "android.intent.action.QUICKBOOT_POWEROFF")

/**
 * Restores the lock after a reboot if the exam is still running, including before
 * the first unlock (LOCKED_BOOT_COMPLETED).
 */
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
        // Unapproved shutdowns are reported as unexpected_shutdown.
        store.addEvent("boot_locked", Util.battery(ctx),
            JSONObject().put("action", intent.action).put("approved", store.powerApproved))
        LockService.start(ctx)
        Util.bringToFront(ctx)
    }
}

/** The moment of shutdown: recorded with the battery level and whether the proctor had approved it. */
class ShutdownReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        if (intent.action !in SHUTDOWN_ACTIONS) return
        val store = LockStore(ctx)
        if (!store.isActive()) return
        store.addEvent(
            "shutdown",
            Util.battery(ctx),
            JSONObject().put("approved", store.powerApproved).put("action", intent.action),
        )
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
        return "إلغاء هذا الإذن أثناء الامتحان يُسجّل كمخالفة."
    }
}
