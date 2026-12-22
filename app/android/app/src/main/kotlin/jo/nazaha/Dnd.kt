package jo.nazaha

import android.app.NotificationManager
import android.content.Context
import android.os.Build

/** Do Not Disturb during the exam. Alarms stay audible: some students depend on a medical alarm. */
object Dnd {
    fun apply(ctx: Context, store: LockStore) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.isNotificationPolicyAccessGranted) return
        try {
            if (store.prevInterruptionFilter == -1) store.prevInterruptionFilter = nm.currentInterruptionFilter
            nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALARMS)
        } catch (_: Exception) {}
    }

    fun restore(ctx: Context, store: LockStore) {
        val prev = store.prevInterruptionFilter
        if (prev == -1) return
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.isNotificationPolicyAccessGranted) return
        // From Android 15 the app only controls its own rule: ALL ends it and leaves the user's setting alone.
        val ownRule = Build.VERSION.SDK_INT >= 35 && ctx.applicationInfo.targetSdkVersion >= 35
        val filter = if (ownRule || prev == NotificationManager.INTERRUPTION_FILTER_UNKNOWN) NotificationManager.INTERRUPTION_FILTER_ALL else prev
        try { nm.setInterruptionFilter(filter) } catch (_: Exception) {}
        store.prevInterruptionFilter = -1
    }
}
