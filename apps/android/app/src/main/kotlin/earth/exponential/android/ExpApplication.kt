// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import android.app.Application
import android.content.Context
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import earth.exponential.android.core.AppConfig
import earth.exponential.android.core.BuildInfo

class ExpApplication : Application(), SingletonImageLoader.Factory {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        container = AppContainer(this, loadConfig(this), loadBuildInfo(this))
        container.start()
    }

    override fun newImageLoader(context: PlatformContext): ImageLoader = container.imageLoader

    companion object {
        fun loadConfig(context: Context): AppConfig =
            runCatching { context.assets.open("app.config.json").bufferedReader().use { AppConfig.parse(it.readText()) } }.getOrDefault(AppConfig())

        fun loadBuildInfo(context: Context): BuildInfo =
            runCatching { context.assets.open("build_info.json").bufferedReader().use { BuildInfo.parse(it.readText()) } }.getOrDefault(BuildInfo())

        fun licenseText(context: Context): String =
            runCatching { context.assets.open("LICENSE.txt").bufferedReader().use { it.readText() } }.getOrDefault("")
    }
}

val Context.container: AppContainer get() = (applicationContext as ExpApplication).container
