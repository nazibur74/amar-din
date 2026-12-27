package com.nazibur.amardin

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import javax.crypto.Cipher

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private var picking: MethodChannel.Result? = null
    private var toSave: ByteArray? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applySecure()
    }

    // Also runs right after a permission dialog closes.
    override fun onResume() {
        super.onResume()
        StepService.start(this)
    }

    override fun onDestroy() {
        worker.execute { Vault.lock() }
        worker.shutdown()
        super.onDestroy()
    }

    /** Hides the app in "recent apps" and blocks screenshots. On by default. */
    private fun applySecure() {
        val flag = WindowManager.LayoutParams.FLAG_SECURE
        if (Vault.prefs(this).getBoolean("secure", true)) window.addFlags(flag)
        else window.clearFlags(flag)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "amardin/native")
            .setMethodCallHandler { call, result ->
                try {
                    onCall(call, result)
                } catch (e: VaultError) {
                    result.error(e.code, null, e.wait)
                } catch (e: Exception) {
                    result.error("failed", e.message, null)
                }
            }
    }

    /** Runs slow work off the screen thread and answers on it. */
    private fun work(result: MethodChannel.Result, block: () -> Any?) {
        worker.execute {
            try {
                val answer = block()
                runOnUiThread { result.success(answer) }
            } catch (e: VaultError) {
                runOnUiThread { result.error(e.code, null, e.wait) }
            } catch (e: Exception) {
                runOnUiThread { result.error("failed", e.message, null) }
            }
        }
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        fun text(key: String): String = call.argument<String>(key) ?: ""
        when (call.method) {
            // Account
            "status" -> work(result) { status() }
            "create" -> work(result) { Vault.create(this, text("password")) }
            "unlock" -> work(result) {
                Vault.unlock(this, text("password"))
                Vault.resetPinTries(this)
                Vault.load(this)
            }
            "unlockPin" -> work(result) {
                Vault.unlockPin(this, text("pin"))
                Vault.load(this)
            }
            "unlockBio" -> askBio(result, Vault.bioCipherToOpen(this)) {
                Vault.openBio(this, it)
                Vault.load(this)
            }
            "load" -> work(result) { Vault.load(this) }
            "lock" -> work(result) { Vault.lock() ; null }
            "save" -> work(result) { Vault.save(this, text("rows")) ; true }
            "changePassword" -> work(result) {
                Vault.changePassword(this, text("old"), text("new")) ; true
            }
            "recover" -> work(result) { Vault.recover(this, text("code"), text("password")) }
            "newRecovery" -> work(result) { Vault.newRecoveryCode(this, text("password")) }
            "setPin" -> work(result) { Vault.setPin(this, call.argument<String>("pin")) ; true }
            "setBio" -> {
                if (call.argument<Boolean>("on") == true) {
                    askBio(result, Vault.bioCipherToSave()) { Vault.saveBio(this, it) ; true }
                } else {
                    Vault.clearBio(this)
                    result.success(true)
                }
            }

            // Choices needed before login
            "setTheme" -> {
                Vault.prefs(this).edit().putString("theme", text("theme")).apply()
                result.success(true)
            }
            "setLang" -> {
                Vault.prefs(this).edit().putString("lang", text("lang")).commit()
                result.success(true)
            }
            "openLink" -> {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(text("url"))))
                result.success(true)
            }
            "setSecure" -> {
                Vault.prefs(this).edit().putBoolean("secure", call.argument<Boolean>("on") == true).commit()
                applySecure()
                result.success(true)
            }

            // Reminders
            "setReminders" -> work(result) {
                Reminders.setPrivate(this, call.argument<Boolean>("private") == true)
                Reminders.replace(this, text("events"))
                true
            }
            "testReminder" -> work(result) { Reminders.test(this) ; true }

            // Steps
            "steps" -> work(result) { StepService.history(this) }
            "healthConnect" -> work(result) { HealthConnect.steps(this) }

            // Backups
            "backup" -> work(result) { Backup.run(this) ; true }
            "dailyBackup" -> work(result) {
                Backup.schedule(this)
                if (Backup.overdue(this)) Backup.run(this)
                true
            }
            "backups" -> work(result) {
                Backup.list(this).map {
                    mapOf("ref" to it.ref, "name" to it.name, "time" to it.time,
                        "size" to it.size, "outside" to it.outside)
                }
            }
            "openBackup" -> work(result) { Backup.open(this, text("ref"), text("secret")) }
            "applyBackup" -> work(result) { Backup.apply(this) ; true }

            // Files
            "pickFolder" -> pick(result, Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), FOLDER)
            "pickBackup" -> pick(result, openable(Intent.ACTION_OPEN_DOCUMENT, "*/*"), BACKUP)
            "pickPhoto" -> pick(result, openable(Intent.ACTION_OPEN_DOCUMENT, "image/*"), PHOTO)
            "export" -> worker.execute {
                try {
                    toSave = Exporter.make(text("format"), text("tables"))
                    val type = when (text("format")) {
                        "pdf" -> "application/pdf"
                        "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                        else -> "application/zip"
                    }
                    val intent = openable(Intent.ACTION_CREATE_DOCUMENT, type)
                        .putExtra(Intent.EXTRA_TITLE, text("name"))
                    runOnUiThread { pick(result, intent, SAVE) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("failed", e.message, null) }
                }
            }

            // Phone
            "health" -> work(result) { health() }
            "requestPermissions" -> {
                val wanted = mutableListOf<String>()
                if (Build.VERSION.SDK_INT >= 29) wanted.add(Manifest.permission.ACTIVITY_RECOGNITION)
                if (Build.VERSION.SDK_INT >= 33) wanted.add(Manifest.permission.POST_NOTIFICATIONS)
                if (wanted.isNotEmpty()) requestPermissions(wanted.toTypedArray(), 1)
                result.success(true)
            }
            "requestHealthConnect" -> {
                if (Build.VERSION.SDK_INT >= 34) requestPermissions(arrayOf(HealthConnect.PERMISSION), 2)
                result.success(Build.VERSION.SDK_INT >= 34)
            }
            "location" -> location(result)
            "openSettings" -> {
                val page = when (text("page")) {
                    "battery" -> Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS
                    else -> Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                }
                val intent = Intent(page)
                if (page == Settings.ACTION_APPLICATION_DETAILS_SETTINGS) {
                    intent.data = Uri.parse("package:$packageName")
                }
                startActivity(intent)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun status(): Map<String, Any> {
        val prefs = Vault.prefs(this)
        val problem = try {
            if (Vault.hasAccount(this)) "" else "none"
        } catch (e: Exception) {
            "damaged"
        }
        return mapOf(
            "account" to problem,
            "theme" to (prefs.getString("theme", "system") ?: "system"),
            "lang" to (prefs.getString("lang", "en") ?: "en"),
            "secure" to prefs.getBoolean("secure", true),
            "pin" to prefs.contains("pin"),
            "bio" to prefs.contains("bio"),
            "bioAvailable" to bioAvailable(),
            "wait" to Vault.waitLeft(this)
        )
    }

    private fun health(): Map<String, Any?> {
        val backup = Backup.prefs(this)
        val steps = StepService.status(this)
        return mapOf(
            "dbOk" to Vault.healthy(this),
            "dbBytes" to Vault.file(this).length(),
            "freeBytes" to filesDir.usableSpace,
            "notifications" to getSystemService(NotificationManager::class.java).areNotificationsEnabled(),
            "exact" to Reminders.exact(this),
            "reminders" to Reminders.upcoming(this),
            "steps" to steps,
            "stepsAt" to StepService.lastAt(this),
            "healthConnect" to HealthConnect.status(this),
            "battery" to getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
            "backupAt" to backup.getLong("okAt", 0),
            "backupOutsideAt" to backup.getLong("outsideAt", 0),
            "backupError" to backup.getString("error", null),
            "backupFolder" to (Backup.folder(this) != null)
        )
    }

    // ---------- fingerprint ----------

    private fun bioAvailable(): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        val manager = getSystemService(BiometricManager::class.java) ?: return false
        @Suppress("DEPRECATION")
        val answer = if (Build.VERSION.SDK_INT >= 30) {
            manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
        } else {
            manager.canAuthenticate()
        }
        return answer == BiometricManager.BIOMETRIC_SUCCESS
    }

    private fun askBio(result: MethodChannel.Result, cipher: Cipher, then: (Cipher) -> Any?) {
        if (!bioAvailable()) throw VaultError("off")
        var answered = false // a second answer would crash the app
        fun cancel(message: String?) {
            if (!answered) result.error("cancelled", message, null)
            answered = true
        }
        BiometricPrompt.Builder(this)
            .setTitle(Vault.say(this, "Unlock Amar Din", "Amar Din খুলুন"))
            .setNegativeButton(
                Vault.say(this, "Use password", "পাসওয়ার্ড ব্যবহার করুন"), mainExecutor
            ) { _, _ -> cancel(null) }
            .build()
            .authenticate(
                BiometricPrompt.CryptoObject(cipher), CancellationSignal(), mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) {
                        if (answered) return
                        answered = true
                        work(result) { then(r.cryptoObject.cipher!!) }
                    }

                    override fun onAuthenticationError(code: Int, message: CharSequence?) {
                        cancel(message?.toString())
                    }
                }
            )
    }

    // ---------- location ----------

    @SuppressLint("MissingPermission")
    private fun location(result: MethodChannel.Result) {
        val permission = Manifest.permission.ACCESS_COARSE_LOCATION
        if (checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(permission), 3)
            result.error("permission", null, null)
            return
        }
        val manager = getSystemService(LocationManager::class.java)
        val last = manager.getProviders(true)
            .mapNotNull { manager.getLastKnownLocation(it) }
            .maxByOrNull { it.time }
        if (last != null) {
            result.success(listOf(last.latitude, last.longitude))
        } else if (Build.VERSION.SDK_INT >= 30 && manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
            manager.getCurrentLocation(LocationManager.NETWORK_PROVIDER, null, mainExecutor) {
                if (it == null) result.error("nolocation", null, null)
                else result.success(listOf(it.latitude, it.longitude))
            }
        } else {
            result.error("nolocation", null, null)
        }
    }

    // ---------- file pickers ----------

    private fun openable(action: String, type: String): Intent =
        Intent(action).addCategory(Intent.CATEGORY_OPENABLE).setType(type)

    private fun pick(result: MethodChannel.Result, intent: Intent, code: Int) {
        picking?.success(null)
        picking = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, code)
        } catch (e: Exception) {
            picking = null
            result.error("failed", e.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode !in listOf(SAVE, FOLDER, BACKUP, PHOTO)) return
        val result = picking ?: return
        picking = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        work(result) {
            when (requestCode) {
                SAVE -> {
                    contentResolver.openOutputStream(uri, "w")!!.use { it.write(toSave!!) }
                    toSave = null
                    "saved"
                }
                FOLDER -> {
                    contentResolver.takePersistableUriPermission(
                        uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    )
                    Backup.prefs(this).edit().putString("folder", uri.toString()).commit()
                    "saved"
                }
                PHOTO -> photo(uri)
                else -> uri.toString()
            }
        }
    }

    /** Crops to a small square, so the photo fits in the encrypted records. */
    private fun photo(uri: Uri): String {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it, null, size) }
        val options = BitmapFactory.Options().apply {
            inSampleSize = maxOf(1, minOf(size.outWidth, size.outHeight) / 256)
        }
        val full = contentResolver.openInputStream(uri)!!.use {
            BitmapFactory.decodeStream(it, null, options)
        } ?: throw VaultError("failed")
        val side = minOf(full.width, full.height)
        val square = Bitmap.createBitmap(
            full, (full.width - side) / 2, (full.height - side) / 2, side, side
        )
        val out = ByteArrayOutputStream()
        Bitmap.createScaledBitmap(square, 256, 256, true).compress(Bitmap.CompressFormat.JPEG, 85, out)
        return Vault.b64(out.toByteArray())
    }

    companion object {
        private const val SAVE = 11
        private const val FOLDER = 12
        private const val BACKUP = 13
        private const val PHOTO = 14
    }
}
