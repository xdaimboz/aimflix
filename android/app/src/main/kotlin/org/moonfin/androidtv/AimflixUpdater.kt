package org.moonfin.androidtv

import android.app.Activity
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.lang.ref.WeakReference
import java.util.UUID

object AimflixUpdater {
    private var aktuelleActivity = WeakReference<Activity>(null)
    private var aktiverEmpfaenger: InstallationsAntwort? = null

    fun register(engine: FlutterEngine, activity: Activity) {
        aktuelleActivity = WeakReference(activity)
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
                            berechtigungOeffnen(activity)
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("einstellungen", e.message, null)
                        }
                    }
                    "installieren" -> {
                        val pfad = (call.arguments as? Map<*, *>)?.get("pfad") as? String
                        val context = activity.applicationContext
                        installationStarten(context, pfad, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun berechtigungOeffnen(activity: Activity) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            for (uri in listOf(Uri.parse("package:${activity.packageName}"), null)) {
                try {
                    activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, uri))
                    return
                } catch (_: ActivityNotFoundException) {
                    // Einige TVs bieten nur eine allgemeinere Einstellungsseite an.
                }
            }
        }
        activity.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS))
    }

    // Registrierung, Broadcast und Abschluss laufen auf dem Hauptthread.
    private class InstallationsAntwort(
        private val context: Context,
        private val result: MethodChannel.Result
    ) : BroadcastReceiver() {
        val action = "${context.packageName}.UPDATE.${UUID.randomUUID()}"

        fun abschliessen(erfolg: Boolean) {
            if (aktiverEmpfaenger !== this) return
            aktiverEmpfaenger = null
            runCatching { context.unregisterReceiver(this) }
                .onFailure { Log.w("AimflixUpdater", "Empfänger konnte nicht abgemeldet werden", it) }
            result.success(erfolg)
        }

        override fun onReceive(ctx: Context, intent: Intent) {
            if (intent.action != action || aktiverEmpfaenger !== this) return
            val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
            Log.i("AimflixUpdater", "Status $status: ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
            if (status != PackageInstaller.STATUS_PENDING_USER_ACTION) {
                abschliessen(status == PackageInstaller.STATUS_SUCCESS)
                return
            }
            try {
                val bestaetigung = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                }
                requireNotNull(bestaetigung) { "Bestätigungsdialog fehlt" }
                val activity = aktuelleActivity.get()
                if (activity != null && !activity.isFinishing && !activity.isDestroyed) {
                    activity.startActivity(bestaetigung)
                } else {
                    ctx.startActivity(bestaetigung.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                }
            } catch (e: Exception) {
                Log.w("AimflixUpdater", "Bestätigung fehlgeschlagen", e)
                abschliessen(false)
            }
        }
    }

    private fun installationStarten(context: Context, pfad: String?, result: MethodChannel.Result) {
        aktiverEmpfaenger?.abschliessen(false)
        val antwort = InstallationsAntwort(context, result)
        val filter = IntentFilter(antwort.action)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(antwort, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                context.registerReceiver(antwort, filter)
            }
        } catch (e: Exception) {
            Log.w("AimflixUpdater", "Registrierung fehlgeschlagen", e)
            result.success(false)
            return
        }
        aktiverEmpfaenger = antwort
        Thread {
            try {
                installieren(context, pfad, antwort.action)
            } catch (e: Exception) {
                Log.w("AimflixUpdater", "Installation fehlgeschlagen", e)
                Handler(Looper.getMainLooper()).post { antwort.abschliessen(false) }
            }
        }.start()
    }

    private fun installieren(context: Context, pfad: String?, action: String) {
        val apk = File(requireNotNull(pfad)).canonicalFile
        require(apk == File(context.cacheDir.canonicalFile, "aimflix-update.apk") &&
            apk.isFile && apk.length() > 0L) {
            "APK abgelehnt: $apk (${apk.length()} Bytes)"
        }
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(context.packageName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val sessionId = installer.createSession(params)
        try {
            installer.openSession(sessionId).use { session ->
                session.openWrite("aimflix.apk", 0, apk.length()).use { ziel ->
                    apk.inputStream().use { quelle -> quelle.copyTo(ziel) }
                    session.fsync(ziel)
                }
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
                val callback = PendingIntent.getBroadcast(
                    context, sessionId, Intent(action).setPackage(context.packageName), flags
                )
                session.commit(callback.intentSender)
            }
        } catch (e: Exception) {
            runCatching { installer.abandonSession(sessionId) }
            throw e
        }
    }
}
