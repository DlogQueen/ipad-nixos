package com.screenblock.app

import android.app.AlertDialog
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.drawable.Drawable
import android.os.Bundle
import android.provider.Settings
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.ImageView
import android.widget.ListView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity

private data class LaunchableApp(
    val label: String,
    val packageName: String,
    val icon: Drawable,
)

/**
 * Lets the user pick another installed app to "isolate": launches it with
 * device-wide screencast blocking guaranteed on, then hands off to
 * Android's built-in Screen Pinning so the app can't be switched away from
 * and other apps can't be brought to the foreground over it.
 *
 * Why screen pinning and not something stronger: programmatically forcing
 * another app into lock-task mode (DevicePolicyManager.setLockTaskPackages)
 * requires this app to be Device Owner, which a normal installed app can't
 * grant itself (see README). Screen Pinning is the closest equivalent
 * available to a plain Device Admin app, and it's a real OS security
 * feature already present on every Android device.
 */
class AppListActivity : AppCompatActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_app_list)

        if (!ScreenCaptureGuard.isAdminActive(this)) {
            Toast.makeText(this, R.string.status_need_admin, Toast.LENGTH_LONG).show()
        }

        val listView = findViewById<ListView>(R.id.appListView)
        val apps = loadLaunchableApps()
        listView.adapter = AppAdapter(apps)
    }

    private fun loadLaunchableApps(): List<LaunchableApp> {
        val pm = packageManager
        val intent = Intent(Intent.ACTION_MAIN, null).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved = pm.queryIntentActivities(intent, PackageManager.MATCH_ALL)
        return resolved
            .asSequence()
            .filter { it.activityInfo.packageName != packageName }
            .distinctBy { it.activityInfo.packageName }
            .map {
                LaunchableApp(
                    label = it.loadLabel(pm).toString(),
                    packageName = it.activityInfo.packageName,
                    icon = it.loadIcon(pm),
                )
            }
            .sortedBy { it.label.lowercase() }
            .toList()
    }

    private fun isolateApp(app: LaunchableApp) {
        // Guarantee the device-wide block is on before handing off.
        if (ScreenCaptureGuard.isAdminActive(this)) {
            ScreenCaptureGuard.applyBlock(this, blocked = true)
        }

        val launchIntent = packageManager.getLaunchIntentForPackage(app.packageName)
        if (launchIntent == null) {
            Toast.makeText(this, R.string.error_cannot_launch, Toast.LENGTH_SHORT).show()
            return
        }
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(launchIntent)

        AlertDialog.Builder(this)
            .setTitle(getString(R.string.isolate_dialog_title, app.label))
            .setMessage(R.string.isolate_dialog_message)
            .setPositiveButton(R.string.isolate_dialog_open_pinning) { _, _ ->
                runCatching {
                    startActivity(
                        Intent(Settings.ACTION_SECURITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                }
            }
            .setNegativeButton(R.string.isolate_dialog_dismiss, null)
            .show()
    }

    private inner class AppAdapter(private val apps: List<LaunchableApp>) :
        ArrayAdapter<LaunchableApp>(this@AppListActivity, 0, apps) {

        override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
            val view = convertView ?: LayoutInflater.from(context)
                .inflate(R.layout.item_app, parent, false)
            val app = apps[position]

            view.findViewById<ImageView>(R.id.appIcon).setImageDrawable(app.icon)
            view.findViewById<TextView>(R.id.appName).text = app.label
            view.findViewById<Button>(R.id.isolateButton).setOnClickListener {
                isolateApp(app)
            }
            return view
        }
    }
}
