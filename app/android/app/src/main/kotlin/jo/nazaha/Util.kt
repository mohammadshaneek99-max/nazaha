package jo.nazaha

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.view.accessibility.AccessibilityManager

object Util {
    fun battery(ctx: Context): Int {
        val bm = ctx.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val v = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        if (v in 0..100) return v
        val i = ctx.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return -1
        val level = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = i.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
        return if (level >= 0 && scale > 0) level * 100 / scale else -1
    }

    fun accessibilityEnabled(ctx: Context): Boolean {
        val am = ctx.getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager
        return am.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
            .any { it.resolveInfo.serviceInfo.packageName == ctx.packageName }
    }

    /** القفل مطبّق فعلاً: الامتحان جارٍ على الجهاز وخدمة الحارس شغّالة. بدونها الطالب يقدر يطلع من التطبيق. */
    fun enforced(ctx: Context, store: LockStore): Boolean {
        if (!store.isActive()) return false
        if (accessibilityEnabled(ctx)) return true
        // وضع المراقبة (بدون إمكانية الوصول): «تمام» طول ما نزاهة قدام الطالب أو الشاشة مطفية.
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
        return appVisible || !pm.isInteractive
    }

    /** شاشة نزاهة ظاهرة قدام الطالب؟ (بيحدّثها MainActivity) */
    @Volatile var appVisible: Boolean = false

    fun bringToFront(ctx: Context) {
        val i = Intent(ctx, MainActivity::class.java).addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP
        )
        try { ctx.startActivity(i) } catch (_: Exception) {}
    }
}
