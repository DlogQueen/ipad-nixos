package com.screenblock.app

import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context

/**
 * Wraps DevicePolicyManager.setScreenCaptureDisabled(), the only public,
 * non-root Android API that blocks screenshots, screen recording, and
 * screen mirroring/casting (Cast/AirPlay-style APIs all render through the
 * same protected surface) across ALL apps, not just this one.
 *
 * Enforcement strength depends on the admin role the user grants:
 *  - Device Owner or an affiliated Profile Owner: enforced system-wide,
 *    can't be bypassed by other apps.
 *  - Plain Device Admin (what this app requests, since it needs no special
 *    provisioning): the OS still honors the restriction on stock AOSP/most
 *    OEM builds, but a small number of OEM skins only fully honor it for
 *    Device Owner apps. Provisioning as Device Owner requires either a
 *    factory-reset device with no accounts, or MDM enrollment.
 */
object ScreenCaptureGuard {

    fun adminComponent(context: Context): ComponentName =
        ComponentName(context, ScreenBlockAdminReceiver::class.java)

    fun isAdminActive(context: Context): Boolean {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        return dpm.isAdminActive(adminComponent(context))
    }

    fun isBlocked(context: Context): Boolean {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        return dpm.getScreenCaptureDisabled(null)
    }

    /** Returns true if the call succeeded (i.e. we currently hold admin rights). */
    fun applyBlock(context: Context, blocked: Boolean): Boolean {
        if (!isAdminActive(context)) return false
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        dpm.setScreenCaptureDisabled(adminComponent(context), blocked)
        return true
    }
}
