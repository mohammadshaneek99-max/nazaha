package jo.nazaha

import android.content.Context
import android.content.res.Configuration
import java.util.Locale

/**
 * Text for what Android shows outside the app, in the language the app itself is using:
 * the one picked in its menu can differ from the phone's.
 */
object Texts {
    fun get(c: Context, id: Int): String {
        val language = LockStore(c).language ?: return c.getString(id)
        val config = Configuration(c.resources.configuration).apply { setLocale(Locale(language)) }
        return c.createConfigurationContext(config).getString(id)
    }
}
