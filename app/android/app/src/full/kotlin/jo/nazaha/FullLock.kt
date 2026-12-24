package jo.nazaha

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.Activity
import android.app.NotificationManager
import android.app.admin.DevicePolicyManager
import android.app.role.RoleManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.view.accessibility.AccessibilityManager

/** Build distributed by a university: monitoring plus the optional full lock. */
val enforcement: Enforcement = FullLock

object FullLock : Enforcement() {
    private const val REQUEST_CODE = 4711

    override fun permissions(activity: Activity): Map<String, Boolean> {
        val nm = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val dpm = activity.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        val pm = activity.getSystemService(Context.POWER_SERVICE) as PowerManager
        return mapOf(
            "accessibility" to guarding(activity),
            "overlay" to Settings.canDrawOverlays(activity),
            "dnd" to nm.isNotificationPolicyAccessGranted,
            "vpn" to (VpnService.prepare(activity) == null),
            "device_admin" to dpm.isAdminActive(ComponentName(activity, NazahaAdminReceiver::class.java)),
            "battery" to pm.isIgnoringBatteryOptimizations(activity.packageName),
            "calls" to callScreeningHeld(activity),
        )
    }

    /** Nazaha as the call-screening app, to reject calls during the exam. Not available before Android 10. */
    private fun callScreeningHeld(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        val rm = ctx.getSystemService(RoleManager::class.java) ?: return true
        return !rm.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING) || rm.isRoleHeld(RoleManager.ROLE_CALL_SCREENING)
    }

    override fun request(activity: Activity, kind: String) {
        val pkg = Uri.parse("package:${activity.packageName}")
        val intent: Intent = when (kind) {
            "accessibility" -> Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
            "overlay" -> Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, pkg)
            "dnd" -> Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)
            "vpn" -> VpnService.prepare(activity)
            "device_admin" -> Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN).apply {
                putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, ComponentName(activity, NazahaAdminReceiver::class.java))
                putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION, Texts.get(activity, R.string.nazaha_admin_explanation))
            }
            "battery" -> Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkg)
            "calls" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                activity.getSystemService(RoleManager::class.java)?.createRequestRoleIntent(RoleManager.ROLE_CALL_SCREENING)
            else null
            else -> null
        } ?: return
        try {
            if (kind == "vpn" || kind == "device_admin" || kind == "calls") activity.startActivityForResult(intent, REQUEST_CODE)
            else activity.startActivity(intent)
        } catch (_: Exception) {
            activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg))
        }
    }

    /** The accessibility guard is switched on in the system settings. */
    override fun guarding(ctx: Context): Boolean {
        val am = ctx.getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager
        return am.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
            .any { it.resolveInfo.serviceInfo.packageName == ctx.packageName }
    }

    override fun examStarted(ctx: Context, store: LockStore) {
        Dnd.apply(ctx, store)
        if (VpnService.prepare(ctx) == null) vpn(ctx, BlackholeVpnService.ACTION_START)
    }

    override fun examEnded(ctx: Context, store: LockStore) {
        Dnd.restore(ctx, store)
        vpn(ctx, BlackholeVpnService.ACTION_STOP)
    }

    override fun restoreSound(ctx: Context, store: LockStore) = Dnd.restore(ctx, store)

    private fun vpn(ctx: Context, action: String) {
        try { ctx.startService(Intent(ctx, BlackholeVpnService::class.java).setAction(action)) } catch (_: Exception) {}
    }
}
