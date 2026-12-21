package jo.nazaha

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.app.Notification
import java.io.File

/** Alarm and notifications on Android, matching the iOS behaviour: the alarm uses the alarm channel so it rings even on silent. */
object Alerts {
    private const val CHANNEL = "nazaha_alerts"
    private var player: MediaPlayer? = null
    private var lastRing = 0L
    private var notifId = 2000

    private fun prefs(c: Context) =
        c.createDeviceProtectedStorageContext().getSharedPreferences("nazaha_alerts", Context.MODE_PRIVATE)

    fun setRunning(c: Context, v: Boolean) = prefs(c).edit().putBoolean("running", v).apply()
    fun running(c: Context): Boolean = prefs(c).getBoolean("running", false)

    /** The student's alarm: only once the exam has actually started, and at most once every 10 seconds. */
    fun studentLeft(c: Context) {
        if (!running(c) || !LockStore(c).isActive()) return
        ring(c, "student_bell")
        notify(c, "ارجع لنزاهة الآن", "خروجك من التطبيق انسجّل عند المراقب")
    }

    @Synchronized
    fun ring(c: Context, sound: String) {
        val now = System.currentTimeMillis()
        if (now - lastRing < 10_000) return
        lastRing = now
        try {
            val name = if (sound == "student_bell") "student_bell" else "doctor_chime"
            val f = File(c.cacheDir, "$name.wav")
            if (!f.exists() || f.length() == 0L) {
                c.assets.open("flutter_assets/assets/sounds/$name.wav").use { input ->
                    f.outputStream().use { input.copyTo(it) }
                }
            }
            val am = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
            if (am.getStreamVolume(AudioManager.STREAM_ALARM) < max / 2) {
                am.setStreamVolume(AudioManager.STREAM_ALARM, max / 2, 0)
            }
            player?.release()
            player = MediaPlayer().apply {
                setAudioAttributes(AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                setDataSource(f.absolutePath)
                setOnCompletionListener { it.release(); if (player === it) player = null }
                prepare()
                start()
            }
        } catch (_: Exception) { }
    }

    fun notify(c: Context, title: String, body: String) {
        try {
            val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            run {
                nm.createNotificationChannel(NotificationChannel(CHANNEL, "تنبيهات الامتحان", NotificationManager.IMPORTANCE_HIGH).apply {
                    setSound(null, null) // the bell plays its own sound
                    enableVibration(true)
                })
            }
            val pi = PendingIntent.getActivity(c, 0, Intent(c, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val n = Notification.Builder(c, CHANNEL)
                .setSmallIcon(android.R.drawable.stat_sys_warning)
                .setContentTitle(title).setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setCategory(Notification.CATEGORY_ALARM)
                .setAutoCancel(true).setContentIntent(pi).build()
            notifId = if (notifId > 2100) 2000 else notifId + 1
            nm.notify(notifId, n)
        } catch (_: Exception) { }
    }
}
