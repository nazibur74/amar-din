package com.nazibur.amardin

import android.content.ContentValues
import android.content.Context
import android.content.SharedPreferences
import android.database.DatabaseErrorHandler
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONArray
import java.io.File
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.BadPaddingException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

class VaultError(val code: String, val wait: Long = 0) : Exception(code)

/**
 * The encrypted database.
 *
 * Every record is sealed with one random data key (AES-256-GCM). The data key
 * is never stored in the open: it is wrapped by the password and, separately,
 * by the recovery code. A wrong password simply fails to unwrap it.
 */
object Vault {
    private const val FILE = "amardin.db"
    private const val VERSION = 1
    private const val ROUNDS = 310_000
    private const val PIN_KEY = "amardin_pin"
    private const val BIO_KEY = "amardin_bio"
    private const val LETTERS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

    private var dataKey: ByteArray? = null
    private var helper: Helper? = null
    private val random = SecureRandom()

    // The empty handler matters: Android's default one deletes a damaged file.
    private class Helper(c: Context) :
        SQLiteOpenHelper(c, FILE, null, VERSION, DatabaseErrorHandler { }) {
        override fun onCreate(db: SQLiteDatabase) {
            db.execSQL("CREATE TABLE rows (k TEXT PRIMARY KEY, p BLOB NOT NULL)")
            db.execSQL("CREATE TABLE meta (k TEXT PRIMARY KEY, v TEXT NOT NULL)")
        }

        // Runs in a transaction: if a step throws, the old data stays as it was.
        // For version 2, add: if (oldVersion < 2) db.execSQL("...")
        override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {}
    }

    fun prefs(c: Context): SharedPreferences = c.getSharedPreferences("vault", Context.MODE_PRIVATE)

    /** Text for notifications, in the language chosen in the app. */
    fun say(c: Context, en: String, bn: String): String =
        if (prefs(c).getString("lang", "en") == "bn") bn else en

    fun file(c: Context): File = c.getDatabasePath(FILE)

    @Synchronized
    fun db(c: Context): SQLiteDatabase {
        val h = helper ?: Helper(c.applicationContext).also {
            copyBeforeUpgrade(c)
            it.setWriteAheadLoggingEnabled(false)
            helper = it
        }
        try {
            return h.writableDatabase
        } catch (e: Exception) {
            h.close()
            helper = null
            throw VaultError("damaged")
        }
    }

    private fun copyBeforeUpgrade(c: Context) {
        val f = file(c)
        if (!f.exists()) return
        val version = try {
            SQLiteDatabase.openDatabase(
                f.path, null, SQLiteDatabase.OPEN_READONLY, DatabaseErrorHandler { }
            ).use { it.version }
        } catch (e: Exception) {
            return
        }
        if (version in 1 until VERSION) {
            f.copyTo(File(c.filesDir, "before-upgrade-v$version.db"), overwrite = true)
        }
    }

    // ---------- small helpers ----------

    fun b64(b: ByteArray): String = Base64.encodeToString(b, Base64.NO_WRAP)
    fun unb64(s: String): ByteArray = Base64.decode(s, Base64.NO_WRAP)

    private fun bytes(n: Int) = ByteArray(n).also { random.nextBytes(it) }

    private fun seal(key: SecretKey, plain: ByteArray, tag: String): ByteArray {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        cipher.updateAAD(tag.toByteArray())
        return cipher.iv + cipher.doFinal(plain)
    }

    private fun open(key: SecretKey, sealed: ByteArray, tag: String): ByteArray {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, sealed, 0, 12))
        cipher.updateAAD(tag.toByteArray())
        return cipher.doFinal(sealed, 12, sealed.size - 12)
    }

    private fun aes(k: ByteArray): SecretKey = SecretKeySpec(k, "AES")

    private fun derive(secret: String, salt: ByteArray, rounds: Int): SecretKey {
        val spec = PBEKeySpec(secret.toCharArray(), salt, rounds, 256)
        return aes(SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded)
    }

    /** "rounds:salt:sealed key" */
    private fun wrap(secret: String, key: ByteArray): String {
        val salt = bytes(16)
        return "$ROUNDS:${b64(salt)}:${b64(seal(derive(secret, salt, ROUNDS), key, "key"))}"
    }

    private fun unwrap(secret: String, wrapped: String): ByteArray {
        val p = wrapped.split(":")
        return open(derive(secret, unb64(p[1]), p[0].toInt()), unb64(p[2]), "key")
    }

    private fun cleanCode(s: String) = s.uppercase().filter { it in LETTERS }

    private fun newCode(): String =
        (1..20).map { LETTERS[random.nextInt(LETTERS.length)] }.joinToString("")
            .chunked(4).joinToString("-")

    private fun rowKey(key: ByteArray, name: String): String {
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(key, "HmacSHA256"))
        return mac.doFinal(name.toByteArray()).joinToString("") { "%02x".format(it) }
    }

    fun meta(c: Context, k: String): String? =
        db(c).rawQuery("SELECT v FROM meta WHERE k = ?", arrayOf(k)).use {
            if (it.moveToFirst()) it.getString(0) else null
        }

    private fun setMeta(db: SQLiteDatabase, k: String, v: String) {
        val row = ContentValues()
        row.put("k", k)
        row.put("v", v)
        db.insertWithOnConflict("meta", null, row, SQLiteDatabase.CONFLICT_REPLACE).also {
            if (it < 0) throw VaultError("failed")
        }
    }

    private fun needKey(): ByteArray = dataKey ?: throw VaultError("locked")

    // ---------- account ----------

    fun hasAccount(c: Context): Boolean = file(c).exists() && meta(c, "password") != null

    /** Makes the account and returns the recovery code. */
    @Synchronized
    fun create(c: Context, password: String): String {
        if (hasAccount(c)) throw VaultError("exists")
        val key = bytes(32)
        val code = newCode()
        val byPassword = wrap(password, key)
        val byCode = wrap(cleanCode(code), key)
        val db = db(c)
        db.beginTransaction()
        try {
            setMeta(db, "password", byPassword)
            setMeta(db, "recovery", byCode)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        dataKey = key
        return code
    }

    fun waitLeft(c: Context): Long =
        maxOf(0L, prefs(c).getLong("until", 0) - System.currentTimeMillis())

    /** Runs an unlock attempt and slows down repeated wrong ones. */
    private fun <T> attempt(c: Context, block: () -> T): T {
        val wait = waitLeft(c)
        if (wait > 0) throw VaultError("wait", wait)
        try {
            val r = block()
            prefs(c).edit().remove("tries").remove("until").commit()
            return r
        } catch (e: BadPaddingException) { // the wrong key was used
            val tries = prefs(c).getInt("tries", 0) + 1
            val pause = if (tries < 5) 0L else minOf(900_000L, 30_000L shl minOf(tries - 5, 5))
            prefs(c).edit().putInt("tries", tries)
                .putLong("until", if (pause == 0L) 0L else System.currentTimeMillis() + pause)
                .commit()
            throw VaultError("wrong", pause)
        }
    }

    @Synchronized
    fun unlock(c: Context, password: String) {
        val wrapped = meta(c, "password") ?: throw VaultError("failed")
        dataKey = attempt(c) { unwrap(password, wrapped) }
    }

    fun lock() {
        dataKey?.fill(0)
        dataKey = null
    }

    @Synchronized
    fun changePassword(c: Context, old: String, new: String) {
        val wrapped = meta(c, "password") ?: throw VaultError("failed")
        val key = attempt(c) { unwrap(old, wrapped) }
        setMeta(db(c), "password", wrap(new, key))
        setPin(c, null)
    }

    /** Sets a new password with the recovery code. Returns the next code. */
    @Synchronized
    fun recover(c: Context, code: String, password: String): String {
        val wrapped = meta(c, "recovery") ?: throw VaultError("failed")
        val key = attempt(c) { unwrap(cleanCode(code), wrapped) }
        val next = newCode()
        val byPassword = wrap(password, key)
        val byCode = wrap(cleanCode(next), key)
        val db = db(c)
        db.beginTransaction()
        try {
            setMeta(db, "password", byPassword)
            setMeta(db, "recovery", byCode)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        setPin(c, null)
        dataKey = key
        return next
    }

    @Synchronized
    fun newRecoveryCode(c: Context, password: String): String {
        val wrapped = meta(c, "password") ?: throw VaultError("failed")
        val key = attempt(c) { unwrap(password, wrapped) }
        val code = newCode()
        setMeta(db(c), "recovery", wrap(cleanCode(code), key))
        return code
    }

    // ---------- PIN and fingerprint (this phone only) ----------

    private fun store(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun makeKey(alias: String, askEachTime: Boolean): SecretKey {
        val spec = KeyGenParameterSpec.Builder(
            alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(askEachTime)
            .build()
        val maker = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        maker.init(spec)
        return maker.generateKey()
    }

    private fun phoneKey(alias: String): SecretKey =
        store().getKey(alias, null) as? SecretKey ?: throw VaultError("off")

    /** A PIN is short, so its copy of the key is also sealed by the phone. */
    @Synchronized
    fun setPin(c: Context, pin: String?) {
        if (pin == null) {
            prefs(c).edit().remove("pin").commit()
            return
        }
        val inner = wrap(pin, needKey()).toByteArray()
        prefs(c).edit().putString("pin", b64(seal(makeKey(PIN_KEY, false), inner, "pin")))
            .putInt("pinTries", 0).commit()
    }

    @Synchronized
    fun unlockPin(c: Context, pin: String) {
        val saved = prefs(c).getString("pin", null) ?: throw VaultError("off")
        val tries = prefs(c).getInt("pinTries", 0)
        if (tries >= 5) throw VaultError("password")
        // Count first, so closing the app in the middle does not give free tries.
        prefs(c).edit().putInt("pinTries", tries + 1).commit()
        val inner = String(open(phoneKey(PIN_KEY), unb64(saved), "pin"))
        try {
            dataKey = unwrap(pin, inner)
        } catch (e: BadPaddingException) {
            throw VaultError("wrong")
        }
        prefs(c).edit().putInt("pinTries", 0).commit()
    }

    fun resetPinTries(c: Context) = prefs(c).edit().putInt("pinTries", 0).apply()

    fun bioCipherToSave(): Cipher {
        needKey()
        return Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(Cipher.ENCRYPT_MODE, makeKey(BIO_KEY, true))
        }
    }

    fun saveBio(c: Context, cipher: Cipher) {
        prefs(c).edit().putString("bio", b64(cipher.iv + cipher.doFinal(needKey()))).commit()
    }

    fun bioCipherToOpen(c: Context): Cipher {
        val saved = unb64(prefs(c).getString("bio", null) ?: throw VaultError("off"))
        try {
            return Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.DECRYPT_MODE, phoneKey(BIO_KEY), GCMParameterSpec(128, saved, 0, 12))
            }
        } catch (e: Exception) { // new fingerprints were added on the phone
            clearBio(c)
            throw VaultError("off")
        }
    }

    fun openBio(c: Context, cipher: Cipher) {
        val saved = unb64(prefs(c).getString("bio", null) ?: throw VaultError("off"))
        dataKey = cipher.doFinal(saved, 12, saved.size - 12)
    }

    fun clearBio(c: Context) {
        prefs(c).edit().remove("bio").commit()
    }

    // ---------- records ----------

    /** All records as JSON text, plus how many could not be read. */
    @Synchronized
    fun load(c: Context): Map<String, Any> {
        val key = aes(needKey())
        val out = ArrayList<String>()
        var bad = 0
        db(c).rawQuery("SELECT k, p FROM rows", null).use {
            while (it.moveToNext()) {
                try {
                    out.add(String(open(key, it.getBlob(1), it.getString(0)), Charsets.UTF_8))
                } catch (e: Exception) {
                    bad++
                }
            }
        }
        return mapOf("rows" to out, "bad" to bad)
    }

    /** json = [[name, record or null], ...]. All of it is saved, or none. */
    @Synchronized
    fun save(c: Context, json: String) {
        val key = needKey()
        val list = JSONArray(json)
        val db = db(c)
        db.beginTransaction()
        try {
            for (i in 0 until list.length()) {
                val item = list.getJSONArray(i)
                val k = rowKey(key, item.getString(0))
                if (item.isNull(1)) {
                    db.delete("rows", "k = ?", arrayOf(k))
                } else {
                    val row = ContentValues()
                    row.put("k", k)
                    row.put("p", seal(aes(key), item.getString(1).toByteArray(Charsets.UTF_8), k))
                    val id = db.insertWithOnConflict("rows", null, row, SQLiteDatabase.CONFLICT_REPLACE)
                    if (id < 0) throw VaultError("failed")
                }
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun healthy(c: Context): Boolean = try {
        db(c).rawQuery("PRAGMA quick_check", null).use {
            it.moveToFirst() && it.getString(0) == "ok"
        }
    } catch (e: Exception) {
        false
    }

    // ---------- used by Backup ----------

    /** Opens a backup's records with its password or recovery code. */
    fun openRows(
        byPassword: String, byCode: String, secret: String, rows: List<Pair<String, ByteArray>>
    ): List<String> {
        val key = try {
            unwrap(secret, byPassword)
        } catch (e: BadPaddingException) {
            try {
                unwrap(cleanCode(secret), byCode)
            } catch (e2: BadPaddingException) {
                throw VaultError("wrong")
            }
        }
        return rows.map { String(open(aes(key), it.second, it.first), Charsets.UTF_8) }
    }

    /** Puts a backup in place of everything here, in one transaction. */
    @Synchronized
    fun replaceAll(
        c: Context, byPassword: String, byCode: String, rows: List<Pair<String, ByteArray>>
    ) {
        if (file(c).exists() && !healthy(c)) {
            // Keep the damaged file for later study and start a clean one.
            helper?.close()
            helper = null
            file(c).renameTo(File(c.filesDir, "damaged-${System.currentTimeMillis()}.db"))
        }
        val db = db(c)
        db.beginTransaction()
        try {
            db.delete("rows", null, null)
            for ((k, p) in rows) {
                val row = ContentValues()
                row.put("k", k)
                row.put("p", p)
                db.insertOrThrow("rows", null, row)
            }
            setMeta(db, "password", byPassword)
            setMeta(db, "recovery", byCode)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        lock()
        prefs(c).edit().remove("pin").remove("bio").remove("tries").remove("until").commit()
    }
}
