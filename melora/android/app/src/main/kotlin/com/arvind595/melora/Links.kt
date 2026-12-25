package com.arvind595.melora

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle

/**
 * Opens a web address: in the app [target] when given, otherwise wherever
 * Android wants it, or in the browser even if an app claims the address.
 */
internal fun Context.openUrl(url: String, target: String?, inBrowser: Boolean): Boolean {
    val uri = Uri.parse(url)
    if (uri.scheme != "https" && uri.scheme != "http") return false
    val view = Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE)
    if (target != null) return launch(view.setPackage(target))
    val browser = if (inBrowser) defaultBrowser() else null
    return (browser != null && launch(Intent(view).setPackage(browser))) || launch(view)
}

internal fun Context.launch(intent: Intent): Boolean = try {
    startActivity(intent)
    true
} catch (_: ActivityNotFoundException) {
    false
} catch (_: SecurityException) {
    false
}

private fun Context.defaultBrowser(): String? {
    val probe = Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com/")).addCategory(Intent.CATEGORY_BROWSABLE)
    val found = packageManager.resolveActivity(probe, PackageManager.MATCH_DEFAULT_ONLY)
    return found?.activityInfo?.packageName?.takeIf { it != "android" }
}

/** Opens a song from a widget in the user's player, without starting Melora. */
class OpenActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val url = intent.dataString
        val app = intent.getStringExtra(APP)
        if (url != null && (app == null || !openUrl(url, app, false))) openUrl(url, null, inBrowser = app == null)
        finish()
    }

    companion object {
        /** The player's package, when songs should open in apps. */
        const val APP = "app"
    }
}
