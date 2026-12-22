package jo.nazaha

import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.sqrt

/**
 * Tells a phone picked up from the desk apart from one lying on it. The lock-screen camera opens
 * without unlocking the phone, so the hand that lifts it is the only sign there is.
 *
 * Judges only a phone that was lying flat first: one in a pocket never counts. Bumping the desk
 * does not count either, because the tilt has to last. Same logic as LiftDetector in AppDelegate.swift.
 */
class LiftDetector {
    companion object {
        private const val REST_MS = 4_000L
        private const val LIFT_MS = 3_000L
        private const val STEADY_DEG = 3.0
        private const val LIFT_DEG = 7.0
        private const val FLAT_DEG = 15.0
        private const val SMOOTH = 0.3
    }

    private var g: DoubleArray? = null
    private var candidate: DoubleArray? = null
    private var candidateAt = 0L
    private var rest: DoubleArray? = null
    private var awaySince = 0L

    /** One accelerometer sample; true once each time the phone is lifted. */
    fun feed(x: Double, y: Double, z: Double, now: Long): Boolean {
        val p = g
        val v = if (p == null) doubleArrayOf(x, y, z) else doubleArrayOf(
            p[0] + SMOOTH * (x - p[0]), p[1] + SMOOTH * (y - p[1]), p[2] + SMOOTH * (z - p[2]))
        g = v
        val r = rest
        if (r == null) {
            val c = candidate
            if (c == null || angle(v, c) > STEADY_DEG || !flat(v)) {
                candidate = v
                candidateAt = now
            } else if (now - candidateAt >= REST_MS) {
                rest = v
                awaySince = 0L
            }
            return false
        }
        if (angle(v, r) <= LIFT_DEG) {
            awaySince = 0L
            return false
        }
        if (awaySince == 0L) awaySince = now
        if (now - awaySince < LIFT_MS) return false
        // Wait until it lies down again before judging the next lift.
        rest = null
        candidate = null
        return true
    }

    private fun flat(v: DoubleArray): Boolean = angle(v, doubleArrayOf(0.0, 0.0, if (v[2] < 0) -1.0 else 1.0)) <= FLAT_DEG

    private fun angle(a: DoubleArray, b: DoubleArray): Double {
        val n = sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]) * sqrt(b[0] * b[0] + b[1] * b[1] + b[2] * b[2])
        if (abs(n) < 1e-6) return 0.0
        return Math.toDegrees(acos(((a[0] * b[0] + a[1] * b[1] + a[2] * b[2]) / n).coerceIn(-1.0, 1.0)))
    }
}
