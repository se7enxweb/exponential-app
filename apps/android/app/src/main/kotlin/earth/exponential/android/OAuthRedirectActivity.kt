// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Receives the shared sign-in redirect `{urlScheme}:/oauth/callback?code=&state=` from the Custom Tab (spec 6) and
 * hands it to [MainActivity], which checks the state and exchanges the code.
 */
class OAuthRedirectActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val data = intent?.data
        startActivity(
            Intent(this, MainActivity::class.java)
                .setAction(Intent.ACTION_VIEW)
                .setData(data)
                .putExtra(MainActivity.EXTRA_OAUTH, true)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
        )
        finish()
    }
}
