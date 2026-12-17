// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import earth.exponential.android.core.Route
import earth.exponential.android.data.SettingsStore
import earth.exponential.android.ui.AppRoot
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import java.util.Locale

class MainActivity : ComponentActivity() {
    private val links = MutableSharedFlow<Route>(extraBufferCapacity = 8, replay = 1)
    val incoming: SharedFlow<Route> get() = links.asSharedFlow()

    /** The UI language of S1 (spec 13): system, English or German. */
    override fun attachBaseContext(newBase: Context) {
        val lang = SettingsStore.language(newBase)
        if (lang.isEmpty()) return super.attachBaseContext(newBase)
        val config = Configuration(newBase.resources.configuration)
        config.setLocale(Locale.forLanguageTag(lang))
        super.attachBaseContext(newBase.createConfigurationContext(config))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) handle(intent)
        setContent { AppRoot(this, incoming) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    private fun handle(intent: Intent?) {
        val data = intent?.data?.toString() ?: return
        val route = Route.parse(data) ?: return
        links.tryEmit(route)
    }

    companion object {
        const val EXTRA_OAUTH = "earth.exponential.android.OAUTH"
    }
}
