// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.settings

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import earth.exponential.android.ExpApplication
import earth.exponential.android.R
import earth.exponential.android.core.AppConfig
import earth.exponential.android.core.BuildInfo
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.LinkRow
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.ReadingColumn
import earth.exponential.android.ui.SectionHeader
import earth.exponential.android.ui.copyText
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.theme.LocalExpColors
import earth.exponential.android.ui.theme.Tokens

/**
 * S2 About (spec 4): program, version, Documentation (doc.exponential.earth first, the primary link), Try it online,
 * copyright, license, credits, support, extending, build your own, links. Every value from build_info.json or the
 * white-label configuration.
 */
@Composable
fun AboutScreen(config: AppConfig, build: BuildInfo, nav: Nav) {
    val context = LocalContext.current
    val s = config.support
    val development = stringResource(R.string.aboutDevelopmentBuild)
    val versionNumber = stringResource(R.string.aboutVersionNumber)
    val branchVersion = stringResource(R.string.aboutBranchVersion)
    val releaseVersion = stringResource(R.string.aboutReleaseVersion)
    val releaseDate = stringResource(R.string.aboutReleaseDate)
    val versionLines = listOf(
        versionNumber to build.version,
        branchVersion to build.branchVersion,
        releaseVersion to (build.tag ?: development),
        releaseDate to build.released,
    )
    val sentence = versionLines.joinToString(". ") { "${it.first}: ${it.second}" } + "."
    ReadingColumn {
        LazyColumn(Modifier.fillMaxSize().testTag("screen_about"), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = Tokens.spaceX3xl)) {
            // 1. Program
            item {
                Row(Modifier.padding(Tokens.spaceLg), verticalAlignment = Alignment.CenterVertically) {
                    Image(painterResource(R.drawable.ic_launcher_foreground), contentDescription = null, modifier = Modifier.size(72.dp).clearAndSetSemantics { })
                    Column(Modifier.padding(start = Tokens.spaceLg)) {
                        Text(config.app.name, style = MaterialTheme.typography.headlineMedium, modifier = Modifier.semantics { heading() }.testTag("about_name"))
                        Text(stringResource(R.string.aboutBuiltOn), style = MaterialTheme.typography.bodyMedium, modifier = Modifier.testTag("about_built_on"))
                    }
                }
            }
            // 2. Version: read as one sentence
            item {
                SectionHeader(stringResource(R.string.aboutVersionHeading))
                Column(Modifier.fillMaxWidth().padding(horizontal = Tokens.spaceLg).semantics(mergeDescendants = true) { contentDescription = sentence }.testTag("about_version")) {
                    versionLines.forEach { (k, v) ->
                        Row {
                            Text(k, style = MaterialTheme.typography.bodyMedium, color = LocalExpColors.current.textSecondary, modifier = Modifier.weight(1f))
                            Text(v, style = MaterialTheme.typography.bodyMedium)
                        }
                    }
                }
                OutlinedButton(onClick = {
                    copyText(context, versionLines.joinToString("\n") { "${it.first}: ${it.second}" })
                }, modifier = Modifier.padding(Tokens.spaceLg)) {
                    ExpIcon(ExpIcons.copy, null); Text(stringResource(R.string.aboutCopyVersion), Modifier.padding(start = Tokens.spaceXs))
                }
            }
            // 3. Documentation, directly under the version, doc.exponential.earth first and primary
            item {
                SectionHeader(stringResource(R.string.aboutDocumentation))
                LinkRow(stringResource(R.string.aboutDocsMain), s.docsUrl, primary = true, testTag = "about_link_docs")
                LinkRow(stringResource(R.string.aboutHeadlessGuide), s.headlessGuideUrl, testTag = "about_link_headless")
                LinkRow(stringResource(R.string.aboutOauthGuide), s.oauthGuideUrl, testTag = "about_link_oauth")
                LinkRow(stringResource(R.string.aboutEzpedia), s.wikiUrl, testTag = "about_link_wiki")
                LinkRow("exponential.earth", s.websiteUrl, testTag = "about_link_website")
            }
            // 4. Try it online
            item {
                SectionHeader(stringResource(R.string.aboutTryOnline))
                LinkRow(stringResource(R.string.aboutFlutterWeb), s.flutterWebUrl, testTag = "about_link_flutter_web")
                LinkRow(stringResource(R.string.aboutWebApp), s.webAppUrl, testTag = "about_link_web_app")
                LinkRow(stringResource(R.string.aboutWebAppAbout), s.webAppAboutUrl, testTag = "about_link_web_about")
            }
            // 5. Copyright, 6. License
            item {
                SectionHeader(stringResource(R.string.aboutCopyright))
                Text(build.copyright(config), style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(horizontal = Tokens.spaceLg).testTag("about_copyright"))
                SectionHeader(stringResource(R.string.aboutLicense))
                Text(stringResource(R.string.aboutLicenseName), style = MaterialTheme.typography.bodyLarge, modifier = Modifier.padding(horizontal = Tokens.spaceLg))
                Text(stringResource(R.string.aboutLicenseSummary), style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(horizontal = Tokens.spaceLg, vertical = Tokens.spaceXs))
                ListRow(stringResource(R.string.aboutLicenseRead), leading = { ExpIcon(ExpIcons.license, null) }, onClick = { nav.controller.navigate("license") })
            }
            // 7. Credits
            item {
                SectionHeader(stringResource(R.string.aboutCredits))
                Text(stringResource(R.string.aboutCreditsBody), style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(horizontal = Tokens.spaceLg))
                Text(stringResource(R.string.aboutContributors) + ": " + build.contributors.ifEmpty { listOf("7x") }.joinToString(", "),
                    style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(Tokens.spaceLg))
                Text(stringResource(R.string.aboutComponents), style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(horizontal = Tokens.spaceLg).semantics { heading() })
            }
            items(build.components.size) { i ->
                val c = build.components[i]
                ListRow(c.name, subtitle = listOfNotNull(c.version, c.license).joinToString(" · "))
            }
            // 8. Support
            item {
                SectionHeader(stringResource(R.string.aboutSupport))
                LinkRow(stringResource(R.string.aboutForum), s.forumUrl)
                LinkRow(stringResource(R.string.aboutWiki), s.wikiUrl)
                LinkRow(stringResource(R.string.aboutIssues), s.issuesUrl)
                LinkRow(stringResource(R.string.aboutCommercial), s.commercialUrl)
            }
            // 9. Extending, 10. Build your own
            item {
                SectionHeader(stringResource(R.string.aboutExtending))
                Text(stringResource(R.string.aboutExtendingBodyAndroid), style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(horizontal = Tokens.spaceLg))
                SectionHeader(stringResource(R.string.aboutBuildOwn))
                Text(stringResource(R.string.aboutBuildOwnBodyAndroid), style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(horizontal = Tokens.spaceLg))
                LinkRow(stringResource(R.string.aboutStoreChecklist), config.app.sourceUrl.trimEnd('/') + "/blob/main/store/OWNER-CHECKLIST.md")
                LinkRow(stringResource(R.string.aboutSourceCode), config.app.sourceUrl)
            }
            // 11. Links
            item {
                SectionHeader(stringResource(R.string.aboutLinks))
                LinkRow(stringResource(R.string.aboutWebsite), s.websiteUrl)
                LinkRow(stringResource(R.string.aboutDocs), s.docsUrl)
            }
        }
    }
}

/** The full GPL text, bundled (spec S2: never only a link). */
@Composable
fun LicenseScreen(nav: Nav) {
    val context = LocalContext.current
    val text = remember { ExpApplication.licenseText(context) }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(Tokens.spaceLg).testTag("screen_license"), verticalArrangement = Arrangement.spacedBy(Tokens.spaceMd)) {
        Text(stringResource(R.string.aboutLicenseName), style = MaterialTheme.typography.titleLarge, modifier = Modifier.semantics { heading() })
        Text(text, style = MaterialTheme.typography.bodySmall)
    }
}
