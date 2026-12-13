package com.p7studio.pixora.engine

import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Collections
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec
import android.util.Base64

/**
 * Native AES-256-GCM writer, wire compatible with lib/core/crypto/folio_crypto.dart
 * and with the previous Kotlin client:
 *
 *  passHash = lowercaseHex(SHA-256("folio_auth_v2:" + code + ":" + password))
 *  key      = PBKDF2-HMAC-SHA256(password, "folio_enc_v2:" + code, 10000, 32 bytes)
 *  envelope = "v1:" + b64(iv) + ":" + b64(ciphertext || tag)
 */
object FolioCrypto {
    private const val VERSION_PREFIX = "v1:"
    private const val GCM_IV_BYTES = 12
    private const val GCM_TAG_BITS = 128
    private const val PBKDF2_ITERATIONS = 10_000
    private const val KEY_BITS = 256
    private const val MAX_KEY_CACHE_SIZE = 32
    const val MAX_PACKAGE_CHARS = 160
    const val MAX_LABEL_CHARS = 80
    const val MAX_USAGE_JSON_BYTES = 21_500

    private val secureRandom = SecureRandom()
    private val keyCache: MutableMap<String, SecretKeySpec> = Collections.synchronizedMap(
        object : LinkedHashMap<String, SecretKeySpec>(MAX_KEY_CACHE_SIZE + 1, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, SecretKeySpec>?): Boolean =
                size > MAX_KEY_CACHE_SIZE
        }
    )

    fun derivePassHash(roomCode: String, password: String): String {
        val input = "folio_auth_v2:${roomCode.trim()}:$password"
        val digest = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(StandardCharsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    fun deriveEncryptionKey(roomCode: String, password: String): SecretKeySpec {
        val cacheKey = derivePassHash(roomCode, password)
        keyCache[cacheKey]?.let { return it }
        val salt = "folio_enc_v2:${roomCode.trim()}".toByteArray(StandardCharsets.UTF_8)
        val spec = PBEKeySpec(password.toCharArray(), salt, PBKDF2_ITERATIONS, KEY_BITS)
        val keyBytes = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
        val key = SecretKeySpec(keyBytes, "AES")
        keyCache[cacheKey] = key
        return key
    }

    fun encrypt(plaintext: String, roomCode: String, password: String): String {
        val key = deriveEncryptionKey(roomCode, password)
        val iv = ByteArray(GCM_IV_BYTES).also { secureRandom.nextBytes(it) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, iv))
        val ciphertext = cipher.doFinal(plaintext.toByteArray(StandardCharsets.UTF_8))
        val ivB64 = Base64.encodeToString(iv, Base64.NO_WRAP)
        val ctB64 = Base64.encodeToString(ciphertext, Base64.NO_WRAP)
        return "$VERSION_PREFIX$ivB64:$ctB64"
    }

    fun decrypt(envelope: String, roomCode: String, password: String): String {
        require(envelope.startsWith(VERSION_PREFIX)) { "Unsupported payload version" }
        val parts = envelope.removePrefix(VERSION_PREFIX).split(":")
        require(parts.size == 2) { "Malformed encrypted payload" }
        val iv = Base64.decode(parts[0], Base64.NO_WRAP)
        val ciphertext = Base64.decode(parts[1], Base64.NO_WRAP)
        require(iv.size == GCM_IV_BYTES) { "Invalid GCM IV length" }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, deriveEncryptionKey(roomCode, password), GCMParameterSpec(GCM_TAG_BITS, iv))
        return String(cipher.doFinal(ciphertext), StandardCharsets.UTF_8)
    }

    // ------------------------------------------------------------- payloads

    fun encodeLivePayload(payload: LiveTelemetryPayload): String = buildString {
        append('{')
        append("\"packageName\":").append(jsonString(payload.packageName.take(MAX_PACKAGE_CHARS))).append(',')
        append("\"appLabel\":").append(jsonString(payload.appLabel.take(MAX_LABEL_CHARS))).append(',')
        append("\"appOpenedAtMs\":").append(payload.appOpenedAtMs.coerceAtLeast(0L)).append(',')
        append("\"isScreenLocked\":").append(payload.isScreenLocked).append(',')
        append("\"isInCall\":").append(payload.isInCall).append(',')
        append("\"syncPaused\":").append(payload.syncPaused).append(',')
        append("\"hasUsagePermission\":").append(payload.hasUsagePermission).append(',')
        append("\"batteryPercent\":").append(payload.batteryPercent.coerceIn(-1, 100)).append(',')
        append("\"isCharging\":").append(payload.isCharging).append(',')
        append("\"screenTime24hMs\":").append(payload.screenTime24hMs.coerceAtLeast(0L)).append(',')
        append("\"updatedAtMs\":").append(payload.updatedAtMs.coerceAtLeast(0L)).append(',')
        append("\"appVersionCode\":").append(payload.appVersionCode.coerceAtLeast(0)).append(',')
        append("\"engineHeartbeatAtMs\":").append(payload.engineHeartbeatAtMs.coerceAtLeast(0L)).append(',')
        append("\"keepAliveTickAtMs\":").append(payload.keepAliveTickAtMs.coerceAtLeast(0L)).append(',')
        append("\"serviceRestartCount\":").append(payload.serviceRestartCount.coerceAtLeast(0)).append(',')
        append("\"liveModeOn\":").append(payload.liveModeOn)
        append('}')
    }

    /** Usage JSON with the 21,500 byte guard: limits [30,20,12,6,3,1]. */
    fun encodeUsageHistory(
        entries: List<RecentAppUsage>,
        updatedAtMs: Long,
        screenTime24hMs: Long = entries.sumOf { it.totalDurationMs.coerceAtLeast(0L) },
        apps24h: List<RecentAppUsage> = emptyList(),
    ): String {
        val safeUpdated = updatedAtMs.coerceAtLeast(0L)
        val safeScreen = screenTime24hMs.coerceAtLeast(0L)
        for (limit in intArrayOf(30, 20, 12, 6, 3)) {
            val candidate = buildUsageJson(entries.take(limit), safeUpdated, safeScreen, apps24h.take(limit))
            if (candidate.toByteArray(StandardCharsets.UTF_8).size <= MAX_USAGE_JSON_BYTES) return candidate
        }
        return buildUsageJson(entries.take(1), safeUpdated, safeScreen, apps24h.take(1))
    }

    private fun buildUsageJson(
        entries: List<RecentAppUsage>,
        updatedAtMs: Long,
        screenTime24hMs: Long,
        apps24h: List<RecentAppUsage>,
    ): String = buildString {
        append('{')
        append("\"updatedAtMs\":").append(updatedAtMs).append(',')
        append("\"screenTime24hMs\":").append(screenTime24hMs).append(',')
        append("\"recentApps\":")
        appendAppUsageArray(this, entries)
        append(",\"apps24h\":")
        appendAppUsageArray(this, apps24h)
        append('}')
    }

    private fun appendAppUsageArray(sb: StringBuilder, entries: List<RecentAppUsage>) {
        sb.append('[')
        entries.forEachIndexed { idx, entry ->
            if (idx > 0) sb.append(',')
            sb.append('{')
            sb.append("\"packageName\":").append(jsonString(entry.packageName.take(MAX_PACKAGE_CHARS))).append(',')
            sb.append("\"appLabel\":").append(jsonString(entry.appLabel.take(MAX_LABEL_CHARS))).append(',')
            sb.append("\"totalDurationMs\":").append(entry.totalDurationMs.coerceAtLeast(0L)).append(',')
            sb.append("\"lastUsedAtMs\":").append(entry.lastUsedAtMs.coerceAtLeast(0L)).append(',')
            sb.append("\"sessionCount\":").append(entry.sessionCount.coerceAtLeast(1))
            sb.append('}')
        }
        sb.append(']')
    }

    private fun jsonString(value: String): String {
        val sb = StringBuilder(value.length + 2)
        sb.append('"')
        value.forEach { ch ->
            when {
                ch == '\\' -> sb.append("\\\\")
                ch == '"' -> sb.append("\\\"")
                ch == '\b' -> sb.append("\\b")
                ch == '\u000C' -> sb.append("\\f")
                ch == '\n' -> sb.append("\\n")
                ch == '\r' -> sb.append("\\r")
                ch == '\t' -> sb.append("\\t")
                ch.code < 0x20 -> sb.append("\\u%04x".format(ch.code))
                else -> sb.append(ch)
            }
        }
        sb.append('"')
        return sb.toString()
    }
}

data class LiveTelemetryPayload(
    val packageName: String = "",
    val appLabel: String = "",
    val appOpenedAtMs: Long = 0L,
    val isScreenLocked: Boolean = false,
    val isInCall: Boolean = false,
    val syncPaused: Boolean = false,
    val hasUsagePermission: Boolean = true,
    val batteryPercent: Int = -1,
    val isCharging: Boolean = false,
    val screenTime24hMs: Long = 0L,
    val updatedAtMs: Long = 0L,
    /**
     * Engine health, added in build 7.
     *
     * The partner used to see a bare "Stale · 28m" with no way to tell an
     * outdated app from a killed process from a paused sync. These fields make
     * the partner's side self-explanatory: which build is running, whether the
     * engine heartbeat is current, how often it had to be resurrected and
     * whether continuous mode is on.
     */
    val appVersionCode: Int = 0,
    val engineHeartbeatAtMs: Long = 0L,
    val keepAliveTickAtMs: Long = 0L,
    val serviceRestartCount: Int = 0,
    val liveModeOn: Boolean = false,
)

data class RecentAppUsage(
    val packageName: String,
    val appLabel: String,
    val totalDurationMs: Long,
    val lastUsedAtMs: Long,
    val sessionCount: Int = 1,
)
