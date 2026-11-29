package org.moonfin.androidtv

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

object AimflixUpdater {
    fun register(engine: FlutterEngine, activity: Activity) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.xdaimboz.aimflix/update")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "darfInstallieren" -> result.success(runCatching {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            activity.packageManager.canRequestPackageInstalls()
                        } else {
                            @Suppress("DEPRECATION")
                            val info = activity.packageManager.getPackageInfo(
                                activity.packageName, PackageManager.GET_PERMISSIONS
                            )
                            info.requestedPermissions?.contains("android.permission.REQUEST_INSTALL_PACKAGES") == true
                        }
                    }.getOrDefault(false))
                    "berechtigungOeffnen" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                activity.startActivity(Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:${activity.packageName}")
                                ))
                            }
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("einstellungen", e.message, null)
                        }
                    }
                    "installieren" -> {
                        val pfad = (call.arguments as? Map<*, *>)?.get("pfad") as? String
                        val context = activity.applicationContext
                        Thread {
                            val gestartet = runCatching { installieren(context, pfad) }.getOrDefault(false)
                            activity.runOnUiThread { result.success(gestartet) }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun installieren(context: Context, pfad: String?): Boolean {
        val apk = File(pfad ?: return false).canonicalFile
        if (apk != File(context.cacheDir.canonicalFile, "aimflix-update.apk") ||
            !apk.isFile || apk.length() == 0L) {
            Log.w("AimflixUpdater", "APK abgelehnt: $apk (${apk.length()} Bytes)")
            return false
        }
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(context.packageName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val action = "${context.packageName}.UPDATE.${UUID.randomUUID()}"
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context, intent: Intent) {
                if (intent.action != action) return
                val wartetAufNutzer = runCatching {
                    val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
                    Log.i("AimflixUpdater", "Status $status: ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
                    if (status != PackageInstaller.STATUS_PENDING_USER_ACTION) return@runCatching false
                    val bestaetigung = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                    } ?: return@runCatching false
                    ctx.startActivity(bestaetigung.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    true
                }.getOrDefault(false)
                if (!wartetAufNutzer) runCatching { ctx.unregisterReceiver(this) }
            }
        }
        val sessionId = installer.createSession(params)
        var registriert = false
        try {
            installer.openSession(sessionId).use { session ->
                session.openWrite("aimflix.apk", 0, apk.length()).use { ziel ->
                    apk.inputStream().use { quelle -> quelle.copyTo(ziel) }
                    session.fsync(ziel)
                }
                val filter = IntentFilter(action)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
                } else {
                    @Suppress("DEPRECATION")
                    context.registerReceiver(receiver, filter)
                }
                registriert = true
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
                val callback = PendingIntent.getBroadcast(
                    context, sessionId, Intent(action).setPackage(context.packageName), flags
                )
                session.commit(callback.intentSender)
            }
            return true
        } catch (e: Exception) {
            Log.w("AimflixUpdater", "Installation fehlgeschlagen", e)
            if (registriert) runCatching { context.unregisterReceiver(receiver) }
            runCatching { installer.abandonSession(sessionId) }
            return false
        }
    }
}
