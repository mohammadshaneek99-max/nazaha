package jo.nazaha

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioManager
import android.os.Handler
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import org.json.JSONObject

/**
 * Signs that a phone is being used without being unlocked: lifted off the desk, back camera on,
 * screen left on, or a call. None needs a permission; no picture, sound or number is read.
 */
class PhoneWatch(
    private val ctx: Context,
    private val main: Handler,
    private val report: (type: String, detail: JSONObject) -> Unit,
) {
    companion object {
        private const val LIT_MIN_MS = 30_000L
        private const val LIT_MAX_MS = 150_000L
        private const val LIT_MARGIN_MS = 15_000L
        private const val CAMERA_MS = 2_000L
        private const val SAMPLE_US = 200_000
        private const val REPEAT_MS = 60_000L
    }

    private val sensors = ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val cameras = ctx.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    private val audio = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val power = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
    private val lift = LiftDetector()
    private val lastAt = HashMap<String, Long>()
    private var started = false
    private var callTicks = 0
    private val openBack = HashSet<String>()

    private val motion = object : SensorEventListener {
        override fun onSensorChanged(e: SensorEvent) {
            if (lift.feed(e.values[0].toDouble(), e.values[1].toDouble(), e.values[2].toDouble(), SystemClock.elapsedRealtime())) {
                send("phone_moved")
            }
        }
        override fun onAccuracyChanged(s: Sensor?, accuracy: Int) {}
    }

    private val cameraOn = Runnable { send("camera_opened") }
    private val cameraWatch = object : CameraManager.AvailabilityCallback() {
        override fun onCameraUnavailable(id: String) {
            // The front camera is skipped: the phone itself uses it to recognise its owner.
            if (facesBack(id) && openBack.add(id)) {
                main.removeCallbacks(cameraOn)
                main.postDelayed(cameraOn, CAMERA_MS)
            }
        }
        override fun onCameraAvailable(id: String) {
            // Registering reports every free camera too; those must not cancel one that is open.
            if (openBack.remove(id) && openBack.isEmpty()) main.removeCallbacks(cameraOn)
        }
    }

    private val lit = object : Runnable {
        override fun run() {
            if (!power.isInteractive) return
            send("screen_lit")
            main.postDelayed(this, REPEAT_MS)
        }
    }

    fun start() {
        if (started) return
        started = true
        sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let { sensors.registerListener(motion, it, SAMPLE_US, main) }
        try { cameras.registerAvailabilityCallback(cameraWatch, main) } catch (_: Exception) {}
        if (power.isInteractive) screenOn()
    }

    fun stop() {
        if (!started) return
        started = false
        sensors.unregisterListener(motion)
        try { cameras.unregisterAvailabilityCallback(cameraWatch) } catch (_: Exception) {}
        openBack.clear()
        main.removeCallbacks(cameraOn)
        main.removeCallbacks(lit)
    }

    /**
     * A notification lights the screen by itself, and it then stays on for the phone's own timeout, because
     * the exam screen shows over the lock. Only a screen that outlasts that timeout was kept on by somebody.
     */
    private fun litAfter(): Long {
        val timeout = Settings.System.getInt(ctx.contentResolver, Settings.System.SCREEN_OFF_TIMEOUT, 30_000).toLong()
        return (timeout + LIT_MARGIN_MS).coerceIn(LIT_MIN_MS, LIT_MAX_MS)
    }

    fun screenOn() { main.removeCallbacks(lit); main.postDelayed(lit, litAfter()) }
    fun screenOff() = main.removeCallbacks(lit)

    /** Called on every service tick: a call that lasts two ticks was answered, not just ringing. */
    fun tick() {
        val inCall = audio.mode == AudioManager.MODE_IN_CALL || audio.mode == AudioManager.MODE_IN_COMMUNICATION
        callTicks = if (inCall) callTicks + 1 else 0
        if (callTicks == 2) send("call_connected")
    }

    private fun facesBack(id: String): Boolean = try {
        cameras.getCameraCharacteristics(id).get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
    } catch (_: Exception) { false }

    private fun send(type: String) {
        // Before the start the student is still holding the phone.
        if (!Alerts.running(ctx)) return
        val now = SystemClock.elapsedRealtime()
        if (now - (lastAt[type] ?: -REPEAT_MS) < REPEAT_MS) return
        lastAt[type] = now
        report(type, JSONObject())
    }
}
