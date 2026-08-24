package com.screenblock.app

import android.app.admin.DevicePolicyManager
import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import android.widget.Button
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity

class MainActivity : AppCompatActivity() {

    private val requestAdmin = registerForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult()
    ) {
        refreshUi()
    }

    private lateinit var statusText: TextView
    private lateinit var adminButton: Button
    private lateinit var toggleButton: Button
    private lateinit var isolateAppButton: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Defense-in-depth: also block screenshots/recording of this app's
        // own window, independent of device-admin status.
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE
        )

        setContentView(R.layout.activity_main)
        statusText = findViewById(R.id.statusText)
        adminButton = findViewById(R.id.adminButton)
        toggleButton = findViewById(R.id.toggleButton)
        isolateAppButton = findViewById(R.id.isolateAppButton)

        adminButton.setOnClickListener { requestOrRevokeAdmin() }
        toggleButton.setOnClickListener { toggleBlock() }
        isolateAppButton.setOnClickListener {
            startActivity(Intent(this, AppListActivity::class.java))
        }

        refreshUi()
    }

    override fun onResume() {
        super.onResume()
        refreshUi()
    }

    private fun requestOrRevokeAdmin() {
        if (ScreenCaptureGuard.isAdminActive(this)) {
            val dpm = getSystemService(DEVICE_POLICY_SERVICE) as DevicePolicyManager
            dpm.removeActiveAdmin(ScreenCaptureGuard.adminComponent(this))
            refreshUi()
        } else {
            val intent = Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN).apply {
                putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, ScreenCaptureGuard.adminComponent(this@MainActivity))
                putExtra(
                    DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                    getString(R.string.device_admin_description)
                )
            }
            requestAdmin.launch(intent)
        }
    }

    private fun toggleBlock() {
        val currentlyBlocked = ScreenCaptureGuard.isBlocked(this)
        val applied = ScreenCaptureGuard.applyBlock(this, blocked = !currentlyBlocked)
        if (!applied) {
            statusText.text = getString(R.string.status_need_admin)
        }
        refreshUi()
    }

    private fun refreshUi() {
        val adminActive = ScreenCaptureGuard.isAdminActive(this)
        adminButton.text = if (adminActive) {
            getString(R.string.button_revoke_admin)
        } else {
            getString(R.string.button_grant_admin)
        }

        toggleButton.isEnabled = adminActive
        if (!adminActive) {
            statusText.text = getString(R.string.status_need_admin)
            return
        }

        val blocked = ScreenCaptureGuard.isBlocked(this)
        toggleButton.text = if (blocked) {
            getString(R.string.button_unblock)
        } else {
            getString(R.string.button_block)
        }
        statusText.text = if (blocked) {
            getString(R.string.status_blocked)
        } else {
            getString(R.string.status_unblocked)
        }
    }
}
