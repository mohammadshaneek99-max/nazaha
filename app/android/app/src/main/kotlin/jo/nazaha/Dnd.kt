package jo.nazaha

import android.app.NotificationManager
import android.content.Context

/**
 * Do Not Disturb for the length of the exam. Alarms stay audible: some students depend on a medical
 * alarm. The previous setting is kept on disk, so it comes back even if the phone was off at the end.
 */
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
        try { nm.setInterruptionFilter(prev) } catch (_: Exception) {}
        store.prevInterruptionFilter = -1
    }
}
