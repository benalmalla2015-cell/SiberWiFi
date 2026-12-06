package com.saiberwifi.network_owner_app

import android.app.Activity
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Debug
import android.util.Log
import java.security.MessageDigest

/**
 * Runtime integrity guard.
 *
 * Blocks tampered / repackaged (reskinned) APKs:
 *  - release build with debuggable flag => someone rebuilt the APK for analysis
 *  - signing certificate not in the trusted list AND not installed from Google
 *    Play => resigned / repackaged copy, exit immediately.
 *
 * Trusted list contains: release upload cert + dev debug cert. Apps installed
 * via Google Play (com.android.vending) are re-signed by Play App Signing, so
 * their cert differs from the upload key — they are allowed by installer check.
 */
object SecurityGuard {

    private const val TAG = "SecurityGuard"
    private const val PLAY_STORE = "com.android.vending"

    // SHA-256 fingerprints (colon-less, uppercase) of trusted signing certs.
    private val TRUSTED_CERT_SHA256 = setOf(
        // release upload key (upload-keystore.jks / saiberwifi-owner-upload)
        "0CC763DA11350E060A0D7031" +
        "54E832CF7A18548898D04B37" +
        "661837F0F3D8054E",
        // local debug keystore
        "917ECA26355BDAB1395921" +
        "596CDE648A86F71C24C30B" +
        "00C5B00BDDE619ED5639",
    )

    fun enforce(activity: Activity) {
        try {
            if (isDebuggableBuild(activity)) {
                if (BuildConfig.DEBUG) return
                kill("release build marked debuggable")
            }
            if (Debug.isDebuggerConnected()) {
                kill("debugger attached")
            }
            if (!isTrustedSignature(activity) && !isInstalledFromPlay(activity)) {
                kill("untrusted signature / installer")
            }
        } catch (t: Throwable) {
            Log.w(TAG, "integrity check failed, closing", t)
            kill("integrity check error")
        }
    }

    private fun isDebuggableBuild(activity: Activity): Boolean =
        (activity.applicationInfo.flags and
            android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0

    private fun isInstalledFromPlay(activity: Activity): Boolean {
        val installer = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                activity.packageManager
                    .getInstallSourceInfo(activity.packageName).installingPackageName
            } else {
                @Suppress("DEPRECATION")
                activity.packageManager.getInstallerPackageName(activity.packageName)
            }
        } catch (t: Throwable) {
            null
        }
        return installer == PLAY_STORE
    }

    private fun isTrustedSignature(activity: Activity): Boolean {
        val info: PackageInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            activity.packageManager.getPackageInfo(
                activity.packageName, PackageManager.GET_SIGNING_CERTIFICATES,
            )
        } else {
            @Suppress("DEPRECATION")
            activity.packageManager.getPackageInfo(
                activity.packageName, PackageManager.GET_SIGNATURES,
            )
        }
        val certs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.signingInfo?.apkContentsSigners ?: emptyArray()
        } else {
            @Suppress("DEPRECATION") info.signatures ?: emptyArray()
        }
        val md = MessageDigest.getInstance("SHA-256")
        return certs.any { cert ->
            val hex = md.digest(cert.toByteArray())
                .joinToString("") { "%02X".format(it) }
            hex in TRUSTED_CERT_SHA256
        }
    }

    private fun kill(reason: String): Nothing {
        Log.e(TAG, "integrity failure: $reason")
        android.os.Process.killProcess(android.os.Process.myPid())
        kotlin.system.exitProcess(1)
    }
}
