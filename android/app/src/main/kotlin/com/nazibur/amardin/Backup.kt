package com.nazibur.amardin

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.provider.DocumentsContract
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

/**
 * Encrypted backups. Records are copied while still sealed, so the daily
 * backup works when the app is locked. Opening one needs its password.
 */
object Backup {
    private const val DAY = 24 * 60 * 60 * 1000L

    class Item(val ref: String, val name: String, val time: Long, val size: Long, val outside: Boolean)

    class Opened(
        val created: Long, val byPassword: String, val byCode: String,
        val rows: List<Pair<String, ByteArray>>
    )

    private var opened: Opened? = null

    fun prefs(c: Context): SharedPreferences = c.getSharedPreferences("backup", Context.MODE_PRIVATE)

    private fun dir(c: Context) = File(c.filesDir, "backups").apply { mkdirs() }

    fun folder(c: Context): Uri? = prefs(c).getString("folder", null)?.let { Uri.parse(it) }

    private fun checksum(rows: JSONArray): String =
        MessageDigest.getInstance("SHA-256").digest(rows.toString().toByteArray())
            .joinToString("") { "%02x".format(it) }

    private fun build(c: Context): String {
        val rows = JSONArray()
        Vault.db(c).rawQuery("SELECT k, p FROM rows ORDER BY k", null).use {
            while (it.moveToNext()) {
                rows.put(JSONArray().put(it.getString(0)).put(Vault.b64(it.getBlob(1))))
            }
        }
        return JSONObject()
            .put("app", "amardin")
            .put("format", 1)
            .put("created", System.currentTimeMillis())
            .put("password", Vault.meta(c, "password"))
            .put("recovery", Vault.meta(c, "recovery"))
            .put("checksum", checksum(rows))
            .put("rows", rows)
            .toString()
    }

    private fun parse(text: String): Opened {
        try {
            val j = JSONObject(text)
            // "nexora" was the old name of this app.
            if (j.getString("app") !in setOf("amardin", "nexora")) throw VaultError("notbackup")
            val list = j.getJSONArray("rows")
            if (checksum(list) != j.getString("checksum")) throw VaultError("damaged")
            val rows = (0 until list.length()).map {
                val r = list.getJSONArray(it)
                r.getString(0) to Vault.unb64(r.getString(1))
            }
            return Opened(j.getLong("created"), j.getString("password"), j.getString("recovery"), rows)
        } catch (e: org.json.JSONException) {
            throw VaultError("notbackup")
        }
    }

    /** Saves a backup and reads it back to prove that it works. */
    @Synchronized
    fun run(c: Context) {
        try {
            if (!Vault.hasAccount(c)) return
            val text = build(c)
            val name = "amardin-" + SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(Date()) + ".amardin"
            val file = File(dir(c), name)
            file.writeText(text)
            parse(file.readText())
            val folder = folder(c)
            if (folder != null) {
                val parent = DocumentsContract.buildDocumentUriUsingTree(
                    folder, DocumentsContract.getTreeDocumentId(folder)
                )
                val uri = DocumentsContract.createDocument(
                    c.contentResolver, parent, "application/octet-stream", name
                ) ?: throw Exception("The backup folder did not accept the file.")
                c.contentResolver.openOutputStream(uri, "w")!!.use { it.write(text.toByteArray()) }
                parse(read(c, uri.toString()))
                prefs(c).edit().putLong("outsideAt", System.currentTimeMillis()).commit()
            }
            prefs(c).edit().putLong("okAt", System.currentTimeMillis()).remove("error").commit()
        } catch (e: Exception) {
            val why = if (e is VaultError) "The records could not be copied."
            else e.message ?: "The backup folder could not be used."
            prefs(c).edit().putString("error", why).putLong("errorAt", System.currentTimeMillis()).commit()
            Reminders.show(
                c, 50,
                Vault.say(c, "Amar Din backup failed", "Amar Din ব্যাকআপ হয়নি"),
                Vault.say(c, "Open Profile > Backup to fix it.", "ঠিক করতে প্রোফাইল > ব্যাকআপ খুলুন।"),
                false
            )
            throw VaultError("backup")
        }
        try {
            prune(c)
        } catch (e: Exception) {
            // Too many old backups is not a failure.
        }
    }

    fun list(c: Context): List<Item> {
        val out = ArrayList<Item>()
        dir(c).listFiles()?.filter { it.name.endsWith(".amardin") }?.forEach {
            out.add(Item(it.path, it.name, it.lastModified(), it.length(), false))
        }
        val folder = folder(c)
        if (folder != null) {
            try {
                val children = DocumentsContract.buildChildDocumentsUriUsingTree(
                    folder, DocumentsContract.getTreeDocumentId(folder)
                )
                val columns = arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_LAST_MODIFIED,
                    DocumentsContract.Document.COLUMN_SIZE
                )
                c.contentResolver.query(children, columns, null, null, null)?.use {
                    while (it.moveToNext()) {
                        val name = it.getString(1) ?: continue
                        // Only files this app made.
                        if (!name.startsWith("amardin-") || !name.contains(".amardin")) continue
                        val uri = DocumentsContract.buildDocumentUriUsingTree(folder, it.getString(0))
                        out.add(Item(uri.toString(), name, it.getLong(2), it.getLong(3), true))
                    }
                }
            } catch (e: Exception) {
                // The folder is gone. The next backup reports it.
            }
        }
        return out.sortedByDescending { it.name }
    }

    /** Keeps the newest 7, then one a week for 4 more weeks. */
    private fun prune(c: Context) {
        for ((_, items) in list(c).groupBy { it.outside }) {
            val weeks = LinkedHashSet<String>()
            for (item in items.drop(7)) {
                val day = item.name.removePrefix("amardin-").take(8)
                val date = SimpleDateFormat("yyyyMMdd", Locale.US).parse(day) ?: continue
                val week = SimpleDateFormat("YYYY-ww", Locale.US).format(date)
                if (weeks.size < 4 && weeks.add(week)) continue
                if (item.outside) DocumentsContract.deleteDocument(c.contentResolver, Uri.parse(item.ref))
                else File(item.ref).delete()
            }
        }
    }

    private fun read(c: Context, ref: String): String =
        if (ref.startsWith("content:")) {
            c.contentResolver.openInputStream(Uri.parse(ref))!!.use { String(it.readBytes()) }
        } else {
            File(ref).readText()
        }

    /** Reads and unlocks a backup without changing anything yet. */
    fun open(c: Context, ref: String, secret: String): Map<String, Any> {
        val b = parse(read(c, ref))
        val rows = Vault.openRows(b.byPassword, b.byCode, secret, b.rows)
        opened = b
        return mapOf("created" to b.created, "rows" to rows)
    }

    fun apply(c: Context) {
        val b = opened ?: throw VaultError("failed")
        try {
            if (Vault.hasAccount(c)) run(c) // so this restore can be undone
        } catch (e: VaultError) {
            // Restoring is often done because the current data is damaged.
        }
        Vault.replaceAll(c, b.byPassword, b.byCode, b.rows)
        opened = null
    }

    fun schedule(c: Context) {
        val at = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 3)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DATE, 1)
        }
        val ring = PendingIntent.getBroadcast(
            c, 7, Intent(c, BackupReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        c.getSystemService(AlarmManager::class.java)
            .setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at.timeInMillis, ring)
    }

    fun overdue(c: Context): Boolean =
        System.currentTimeMillis() - prefs(c).getLong("okAt", 0) > DAY
}

class BackupReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val done = goAsync()
        thread {
            try {
                Backup.run(context.applicationContext)
            } catch (e: Exception) {
                // Backup.run has already told the user.
            } finally {
                Backup.schedule(context.applicationContext)
                done.finish()
            }
        }
    }
}
