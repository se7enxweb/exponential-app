// SPDX-License-Identifier: GPL-2.0-or-later
import groovy.json.JsonSlurper
import java.util.Properties
import javax.inject.Inject

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.ksp)
}

// The repository root (apps/android/app -> ../../..): shared config, contract, design, l10n, LICENSE.
val repoRoot: File = rootProject.projectDir.parentFile.parentFile

// White-label configuration (spec 14). The native Android app has its own store identity: the optional object
// "android" names it; null or missing values default to app.bundleId + ".android", app.urlScheme + ".android" and
// app.name + " for Android". Sign-in uses the shared redirect {app.urlScheme}:/oauth/callback.
@Suppress("UNCHECKED_CAST")
val whiteLabel: Map<String, Any?> = JsonSlurper().parse(File(repoRoot, "config/app.config.json")) as Map<String, Any?>
val wlApp = whiteLabel["app"] as Map<String, Any?>
@Suppress("UNCHECKED_CAST")
val wlAndroid = (whiteLabel["android"] as? Map<String, Any?>).orEmpty()
val appId = (wlAndroid["applicationId"] as String?) ?: "${wlApp["bundleId"]}.android"
val deepLinkScheme = (wlAndroid["deepLinkScheme"] as String?) ?: "${wlApp["urlScheme"]}.android"
val oauthScheme = wlApp["urlScheme"] as String
val webHost = (wlApp["webOrigin"] as String?)?.removePrefix("https://")?.substringBefore('/') ?: "app.exponential.earth"
val launcherName = (wlAndroid["displayName"] as String?) ?: (wlApp["name"] as String)

val versionProps = Properties().apply { File(rootProject.projectDir, "version.properties").inputStream().use { load(it) } }

/** Copies the shared files into the app's assets and writes build_info.json (spec S2) with tools/build_info.py. */
abstract class SharedAssetsTask @Inject constructor(private val exec: ExecOperations) : DefaultTask() {
    @get:InputDirectory @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val graphqlDir: DirectoryProperty
    @get:InputFile @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val configFile: RegularFileProperty
    @get:InputFile @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val licenseFile: RegularFileProperty
    @get:InputFile @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val buildInfoScript: RegularFileProperty
    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    init {
        // build_info.json carries the commit and the build date: never up to date
        outputs.upToDateWhen { false }
    }

    @TaskAction
    fun run() {
        val out = outputDir.get().asFile
        out.deleteRecursively()
        File(out, "graphql").mkdirs()
        graphqlDir.get().asFile.listFiles { f -> f.name.endsWith(".graphql") }!!.forEach {
            it.copyTo(File(out, "graphql/${it.name}"), overwrite = true)
        }
        configFile.get().asFile.copyTo(File(out, "app.config.json"), overwrite = true)
        licenseFile.get().asFile.copyTo(File(out, "LICENSE.txt"), overwrite = true)
        exec.exec {
            commandLine("python3", buildInfoScript.get().asFile.absolutePath, "--out", out.absolutePath)
        }
    }
}

val sharedAssets = tasks.register<SharedAssetsTask>("sharedAssets") {
    graphqlDir.set(File(repoRoot, "contract/graphql"))
    configFile.set(File(repoRoot, "config/app.config.json"))
    licenseFile.set(File(repoRoot, "LICENSE"))
    buildInfoScript.set(File(rootProject.projectDir, "tools/build_info.py"))
    outputDir.set(layout.buildDirectory.dir("generated/sharedAssets"))
}

android {
    namespace = "earth.exponential.android"
    compileSdk = 36

    defaultConfig {
        applicationId = appId
        minSdk = 26
        targetSdk = 36
        versionCode = versionProps.getProperty("versionCode").toInt()
        versionName = versionProps.getProperty("versionName")
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        manifestPlaceholders["oauthScheme"] = oauthScheme
        manifestPlaceholders["deepLinkScheme"] = deepLinkScheme
        manifestPlaceholders["webHost"] = webHost
        resValue("string", "launcher_name", launcherName)
        buildConfigField("String", "DEEP_LINK_SCHEME", "\"$deepLinkScheme\"")
        buildConfigField("String", "OAUTH_SCHEME", "\"$oauthScheme\"")
    }

    signingConfigs {
        // CI signs when the owner's upload key is in the secrets (store/OWNER-CHECKLIST.md); otherwise unsigned.
        val keystore = System.getenv("ANDROID_KEYSTORE_PATH")
        if (!keystore.isNullOrBlank() && File(keystore).exists()) {
            create("upload") {
                storeFile = File(keystore)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("upload")
        }
        debug {
            buildConfigField("Boolean", "ALLOW_HTTP", "true")
        }
        release {
            buildConfigField("Boolean", "ALLOW_HTTP", "false")
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
        animationsDisabled = true
    }

    packaging {
        resources.excludes += setOf("/META-INF/{AL2.0,LGPL2.1}", "/META-INF/LICENSE*", "/META-INF/NOTICE*")
    }

    lint {
        warningsAsErrors = false
        abortOnError = true
        checkReleaseBuilds = false
        disable += setOf("MissingTranslation", "ObsoleteLintCustomCheck")
    }

    androidResources {
        @Suppress("UnstableApiUsage")
        generateLocaleConfig = true
    }
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets?.addGeneratedSourceDirectory(sharedAssets, SharedAssetsTask::outputDir)
    }
}

kotlin {
    jvmToolchain(17)
}

ksp {
    arg("room.schemaLocation", "$projectDir/schemas")
}

dependencies {
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.process)
    implementation(libs.androidx.navigation.compose)
    implementation(libs.androidx.room.runtime)
    implementation(libs.androidx.room.ktx)
    ksp(libs.androidx.room.compiler)
    implementation(libs.androidx.browser)
    implementation(libs.androidx.security.crypto)

    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.graphics)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.compose.material3)
    debugImplementation(libs.compose.ui.tooling)
    debugImplementation(libs.compose.ui.test.manifest)

    implementation(libs.coil.compose)
    implementation(libs.coil.network.okhttp)
    implementation(libs.okhttp)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.exponential.client)

    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.okhttp.mockwebserver)

    androidTestImplementation(platform(libs.compose.bom))
    androidTestImplementation(libs.compose.ui.test.junit4)
    androidTestImplementation(libs.androidx.test.junit)
    androidTestImplementation(libs.androidx.test.runner)
    androidTestImplementation(libs.androidx.espresso.intents)
}
