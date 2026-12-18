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
 * بعد إعادة تشغيل الجهاز: إن كان الامتحان لم ينتهِ، يعود الحجز فوراً.
 * يعمل أيضاً قبل فتح قفل الشاشة (LOCKED_BOOT_COMPLETED).
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        // المستقبِل مفتوح للنظام؛ أي تطبيق ثاني يبعت نداء مزوّر بينهمل
        if (intent.action !in BOOT_ACTIONS) return
        val store = LockStore(ctx)
        if (!store.locked) return
        if (!store.isActive()) {
            // انتهى الامتحان والجهاز مطفأ
            store.clearLock()
            store.addEvent("lock_ended", Util.battery(ctx))
            return
        }
        // approved: هل كان الإطفاء بموافقة المراقب؟ إذا لا، السيرفر بيعتبره إطفاء بدون إذن
        store.addEvent("boot_locked", Util.battery(ctx),
            JSONObject().put("action", intent.action).put("approved", store.powerApproved))
        LockService.start(ctx)
        Util.bringToFront(ctx)
    }
}

/** لحظة الإطفاء: تُسجّل مع نسبة البطارية وهل كان بإذن المراقب. */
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

/** مسؤول الجهاز: يمنع حذف التطبيق ما دام مفعّلاً. */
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
