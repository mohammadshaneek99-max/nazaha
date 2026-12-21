package jo.nazaha

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.view.accessibility.AccessibilityEvent
import org.json.JSONObject

/**
 * Android enforcement: during an exam any other app's window is replaced by Nazaha.
 * Outside an exam it does nothing and never reads window content.
 */
class GuardAccessibilityService : AccessibilityService() {
    private lateinit var store: LockStore
    private var lastEventAt = 0L
    private var launcherPkgs: Set<String> = emptySet()

    // Emergency dialer only.
    private val allowedClasses = listOf("EmergencyDialer", "EmergencyActivity", "EmergencyInfo")

    override fun onServiceConnected() {
        super.onServiceConnected()
        store = LockStore(this)
        launcherPkgs = packageManager.queryIntentActivities(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), 0
        ).map { it.activityInfo.packageName }.toSet()
        if (store.isActive()) Util.bringToFront(this)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null || event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        if (!::store.isInitialized) store = LockStore(this)
        if (!store.isActive()) return

        val pkg = event.packageName?.toString() ?: return
        val cls = event.className?.toString() ?: ""
        if (pkg == packageName) return
        if (allowedClasses.any { cls.contains(it) }) return

        // The power menu is dismissed unless the proctor approved a shutdown. A forced
        // hardware shutdown cannot be prevented on any phone, but it is recorded and reported.
        val isPowerMenu = cls.contains("GlobalActions", ignoreCase = true) ||
            cls.contains("PowerMenu", ignoreCase = true) || cls.contains("ShutdownDialog", ignoreCase = true)
        if (isPowerMenu) {
            if (store.powerApproved) return
            performGlobalAction(GLOBAL_ACTION_BACK)
            val now = System.currentTimeMillis()
            if (now - lastEventAt > 15_000) {
                lastEventAt = now
                store.addEvent("exit_attempt", Util.battery(this), JSONObject().put("kind", "power_menu"))
            }
            return
        }

        // Notification shade or quick settings.
        if (pkg == "com.android.systemui") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                performGlobalAction(GLOBAL_ACTION_DISMISS_NOTIFICATION_SHADE)
            } else {
                performGlobalAction(GLOBAL_ACTION_BACK)
            }
            return
        }

        // Launcher or any other app: bring Nazaha back immediately.
        Util.bringToFront(this)

        // A real app (not system UI) counts as an exit attempt, logged at most every 15 s.
        val isLauncher = pkg in launcherPkgs
        val now = System.currentTimeMillis()
        if (!isLauncher && now - lastEventAt > 15_000) {
            lastEventAt = now
            val reason = if (pkg == "com.android.settings" || cls.contains(Settings::class.java.simpleName)) "settings" else "app"
            store.addEvent("exit_attempt", Util.battery(this), JSONObject().put("pkg", pkg).put("kind", reason))
            Alerts.studentLeft(this)
        }
    }

    override fun onInterrupt() {}

    override fun onUnbind(intent: Intent?): Boolean {
        // Disabling the service mid-exam is rare (settings are blocked) but recorded.
        if (::store.isInitialized && store.isActive()) {
            store.addEvent("exit_attempt", Util.battery(this), JSONObject().put("kind", "accessibility_disabled"))
        }
        return super.onUnbind(intent)
    }
}
