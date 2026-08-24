package com.screenblock.app

import android.app.admin.DeviceAdminReceiver
import android.content.Context
import android.content.Intent

class ScreenBlockAdminReceiver : DeviceAdminReceiver() {

    override fun onEnabled(context: Context, intent: Intent) {
        super.onEnabled(context, intent)
        ScreenCaptureGuard.applyBlock(context, blocked = true)
    }

    override fun onDisabled(context: Context, intent: Intent) {
        // The system clears our device-admin-backed restriction automatically
        // when admin rights are revoked; nothing else to do here.
        super.onDisabled(context, intent)
    }
}
