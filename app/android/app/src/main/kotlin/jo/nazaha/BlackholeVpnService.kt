package jo.nazaha

import android.content.Intent
import android.net.VpnService
import android.os.ParcelFileDescriptor

/**
 * On-device VPN with no server: routes every other app's traffic nowhere,
 * excluding Nazaha itself so heartbeats keep flowing.
 * Packets are never read or forwarded, only dropped.
 */
class BlackholeVpnService : VpnService() {
    companion object {
        const val ACTION_START = "jo.nazaha.vpn.START"
        const val ACTION_STOP = "jo.nazaha.vpn.STOP"
    }

    private var tun: ParcelFileDescriptor? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                close()
                stopSelf()
                return START_NOT_STICKY
            }
            else -> {
                if (!LockStore(this).isActive()) {
                    close(); stopSelf(); return START_NOT_STICKY
                }
                if (tun == null) establish()
            }
        }
        return START_STICKY
    }

    private fun establish() {
        try {
            tun = Builder()
                .setSession("نزاهة — وضع الامتحان")
                .addAddress("10.111.0.1", 32)
                .addAddress("fd00:111::1", 128)
                .addRoute("0.0.0.0", 0)
                .addRoute("::", 0)
                .addDnsServer("10.111.0.1")
                .addDisallowedApplication(packageName)
                .establish()
            if (tun == null) LockStore(this).addEvent("lock_failed", Util.battery(this))
        } catch (_: Exception) {
            // e.g. another app holds an always-on VPN; recorded so the proctor knows.
            LockStore(this).addEvent("lock_failed", Util.battery(this))
        }
    }

    private fun close() {
        try { tun?.close() } catch (_: Exception) {}
        tun = null
    }

    override fun onRevoke() {
        // Revoked by the system or the user mid-exam.
        val s = LockStore(this)
        if (s.isActive()) s.addEvent("exit_attempt", Util.battery(this), org.json.JSONObject().put("kind", "vpn_revoked"))
        close()
        super.onRevoke()
    }

    override fun onDestroy() {
        close()
        super.onDestroy()
    }
}
