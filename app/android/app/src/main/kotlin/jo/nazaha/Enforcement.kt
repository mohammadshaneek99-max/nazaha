package jo.nazaha

import android.app.Activity
import android.content.Context

/**
 * What the `full` flavor adds to monitoring: it keeps other apps, their network, calls and
 * notifications away during the exam. The `play` flavor keeps these defaults and only reports.
 * Each flavor's source set provides the `enforcement` instance.
 */
open class Enforcement {
    /** The special accesses of the full lock and whether each is granted, under the names the Dart side uses. */
    open fun permissions(activity: Activity): Map<String, Boolean> = emptyMap()

    /** Opens the system screen that grants [kind]. */
    open fun request(activity: Activity, kind: String) {}

    /** Other apps are kept out, not only reported. */
    open fun guarding(ctx: Context): Boolean = false

    open fun examStarted(ctx: Context, store: LockStore) {}

    open fun examEnded(ctx: Context, store: LockStore) {}

    /** For an exam that ended while nothing was running: gives the student's own sound setting back. */
    open fun restoreSound(ctx: Context, store: LockStore) {}
}
