package jo.nazaha

import android.app.admin.DeviceAdminReceiver
import android.content.Context
import android.content.Intent
import org.json.JSONObject

/** Device admin: blocks uninstalling the app while it is active. */
class NazahaAdminReceiver : DeviceAdminReceiver() {
    override fun onDisableRequested(context: Context, intent: Intent): CharSequence {
        val store = LockStore(context)
        if (store.isActive()) {
            store.addEvent("exit_attempt", Util.battery(context), JSONObject().put("kind", "admin_disable"))
            Util.bringToFront(context)
        }
        return Texts.get(context, R.string.nazaha_admin_disable_warning)
    }
}
