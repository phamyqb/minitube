// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.core

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.net.URI
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlin.random.Random

/**
 * YouTube account sign-in with the TV "device code" flow, then personal feeds through the
 * TVHTML5 client with a Bearer token (same as the iOS app's Account.swift).
 */
object Account {
    sealed interface Login {
        data object Idle : Login
        data class Working(val message: String) : Login
        data class Code(val code: String, val url: String) : Login
        data class Error(val message: String) : Login
    }

    var login by mutableStateOf<Login>(Login.Idle); private set
    var name by mutableStateOf(""); private set
    var handle by mutableStateOf(""); private set
    var signedIn by mutableStateOf(false); private set

    private const val clientId = "861556708454-d6dlm3lh05idd8npek18k6be8ba3oc68.apps.googleusercontent.com"
    private const val clientSecret = "SboVhoG9s0rNafixCSGGKXAT"
    private const val scope = "http://gdata.youtube.com https://www.googleapis.com/auth/youtube-paid-content"
    private const val tvVersion = "7.20260901.15.00"
    private const val tvUA = "Mozilla/5.0 (Linux armeabi-v7a; Android 7.1.2; Fire OS 6.0) Cobalt/22.lts.3.306369-gold (unlike Gecko) v8/8.8.278.8-jit gles Starboard/13, Amazon_ATV_mediatek8695_2019/NS6294 (Amazon, AFTMM, Wireless) com.amazon.firetv.youtube/22.3.r2.v66.0"

    private var refresh = ""
    private var access = ""
    private var accessUntil = 0L
    private var loginJob: Job? = null
    private val prefs by lazy { Ctx.app.getSharedPreferences("account", 0) }

    fun load() {
        refresh = SecureStore.get("refresh") ?: ""
        name = prefs.getString("name", "") ?: ""
        handle = prefs.getString("handle", "") ?: ""
        signedIn = refresh.isNotEmpty()
    }

    private val deviceId: String
        get() = prefs.getString("device", null) ?: (0 until 32).joinToString("") { "%x".format(Random.nextInt(16)) }
            .also { prefs.edit().putString("device", it).apply() }

    private suspend fun post(url: String, body: Map<String, Any?>, headers: Map<String, String> = emptyMap()): Pair<J, Int> {
        val r = Http.postJson(url, body, mapOf("Content-Type" to "application/json", "User-Agent" to tvUA) + headers)
        return (Js.parse(r.body).obj() ?: emptyMap()) to r.status
    }

    // MARK: sign-in
    fun startLogin() {
        if (login is Login.Working || login is Login.Code) return
        loginJob?.cancel()
        login = Login.Working(L("Đang lấy mã đăng nhập…"))
        loginJob = Ctx.scope.launch { runLogin() }
    }

    /** the page we open for the user must be https on a Google/YouTube domain, whatever the server says */
    fun safeVerificationURL(s: String?): String {
        val fallback = "https://www.google.com/device"
        val u = try { URI(s ?: return fallback) } catch (_: Exception) { return fallback }
        val h = u.host?.lowercase() ?: return fallback
        val okHost = h == "google.com" || h.endsWith(".google.com") || h == "youtube.com" || h.endsWith(".youtube.com")
        return if (u.scheme == "https" && okHost) s else fallback
    }

    fun cancelLogin() { loginJob?.cancel(); login = Login.Idle }

    private suspend fun runLogin() {
        try {
            val (r, st) = post("https://www.youtube.com/o/oauth2/device/code",
                mapOf("client_id" to clientId, "device_id" to deviceId, "model_name" to "ytlr::", "scope" to scope))
            val dc = r["device_code"].str(); val uc = r["user_code"].str()
            if (dc == null || uc == null) { login = Login.Error(r["error"].str() ?: "HTTP $st"); return }
            val url = safeVerificationURL(r["verification_url"].str())
            val until = System.currentTimeMillis() + ((r["expires_in"].num() ?: 1800.0) * 1000).toLong()
            var interval = maxOf(3.0, r["interval"].num() ?: 5.0)
            login = Login.Code(uc, url)
            while (Ctx.scope.isActive) {
                delay((interval * 1000).toLong())
                if (System.currentTimeMillis() > until) { login = Login.Error(L("Mã đã hết hạn, hãy lấy mã mới")); return }
                val t = try {
                    post("https://www.youtube.com/o/oauth2/token",
                        mapOf("code" to dc, "client_id" to clientId, "client_secret" to clientSecret, "grant_type" to "http://oauth.net/grant_type/device/1.0")).first
                } catch (e: CancellationException) { throw e } catch (_: Exception) { continue }
                val rt = t["refresh_token"].str(); val at = t["access_token"].str()
                if (rt != null && at != null) {
                    refresh = rt; access = at
                    accessUntil = System.currentTimeMillis() + (((t["expires_in"].num() ?: 3600.0) - 120) * 1000).toLong()
                    SecureStore.set("refresh", rt)
                    signedIn = true
                    login = Login.Working(L("Đang lấy tên tài khoản…"))
                    fetchName()
                    login = Login.Idle
                    return
                }
                when (val e = t["error"].str()) {
                    null, "authorization_pending" -> continue
                    "slow_down" -> interval += 3
                    "access_denied" -> { login = Login.Error(L("Bạn đã từ chối đăng nhập")); return }
                    "expired_token" -> { login = Login.Error(L("Mã đã hết hạn, hãy lấy mã mới")); return }
                    else -> { login = Login.Error(e); return }
                }
            }
        } catch (e: CancellationException) {
        } catch (e: Exception) { login = Login.Error(e.message ?: e.toString()) }
    }

    fun signOut() {
        loginJob?.cancel()
        refresh = ""; access = ""; name = ""; handle = ""; signedIn = false; login = Login.Idle
        SecureStore.delete("refresh")
        prefs.edit().remove("name").remove("handle").apply()
    }

    // MARK: tokens
    private suspend fun refreshAccess(): Boolean {
        if (refresh.isEmpty()) return false
        val r = try {
            post("https://www.youtube.com/o/oauth2/token",
                mapOf("refresh_token" to refresh, "client_id" to clientId, "client_secret" to clientSecret, "grant_type" to "refresh_token")).first
        } catch (e: CancellationException) { throw e } catch (_: Exception) { return false }
        access = r["access_token"].str() ?: return false
        accessUntil = System.currentTimeMillis() + ((maxOf(60.0, r["expires_in"].num() ?: 3600.0) - 120) * 1000).toLong()
        return true
    }

    // MARK: TV calls
    private suspend fun tvCall(endpoint: String, extra: Map<String, Any?>): J {
        if (!signedIn) throw AppError(L("Chưa đăng nhập"))
        repeat(2) { attempt ->
            if (attempt > 0 || access.isEmpty() || System.currentTimeMillis() > accessUntil) {
                if (!refreshAccess()) throw AppError(L("Phiên đăng nhập đã hết hạn"))
            }
            val body = extra.toMutableMap()
            body["context"] = mapOf(
                "client" to mapOf("clientName" to "TVHTML5", "clientVersion" to tvVersion, "hl" to (if (Lang.current == "en") "en" else "vi"), "gl" to "VN",
                    "tvAppInfo" to mapOf("appQuality" to "TV_APP_QUALITY_FULL_ANIMATION", "zylonLeftNav" to true),
                    "webpSupport" to false, "animatedWebpSupport" to false),
                "user" to mapOf("enableSafetyMode" to false))
            val (r, st) = post("https://www.youtube.com/youtubei/v1/$endpoint?prettyPrint=false", body,
                mapOf("Authorization" to "Bearer $access", "X-YouTube-Client-Name" to "7", "X-YouTube-Client-Version" to tvVersion))
            if (st != 401) return r
        }
        throw AppError(L("Phiên đăng nhập đã hết hạn"))
    }

    suspend fun feed(browseId: String, continuation: String? = null): Page {
        val videos = ArrayList<VideoItem>()
        var next: String? = null
        var cont = continuation
        var dry = 0
        // TV pages often repeat videos or hold only Shorts: follow the token through a few empty pages
        for (i in 0 until 6) {
            val r = tvCall("browse", cont?.let { mapOf("continuation" to it) } ?: mapOf("browseId" to browseId))
            val p = Parser.parse(r)
            videos += p.videos
            next = p.next
            dry = if (p.videos.isEmpty()) dry + 1 else 0
            if (videos.isNotEmpty() || p.next == null || dry >= 3 || p.next == cont) break
            cont = p.next
        }
        return Page(videos = videos, next = next)
    }

    private suspend fun fetchName() {
        val r = try {
            tvCall("account/accounts_list", mapOf("accountReadMask" to mapOf("returnOwner" to true, "returnBrandAccounts" to true, "returnPersonaAccounts" to false)))
        } catch (e: CancellationException) { throw e } catch (_: Exception) { return }
        val ai = find(r, "accountItem").obj() ?: return
        name = text(ai["accountName"]); handle = text(ai["channelHandle"])
        prefs.edit().putString("name", name).putString("handle", handle).apply()
    }
}

/** Small secret store: values encrypted with an AES-GCM key that never leaves the Android Keystore. */
object SecureStore {
    private const val alias = "minitube.account"
    private val prefs by lazy { Ctx.app.getSharedPreferences("secure", 0) }

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getEntry(alias, null) as? KeyStore.SecretKeyEntry)?.let { return it.secretKey }
        val g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        g.init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        return g.generateKey()
    }

    fun set(k: String, v: String) {
        try {
            val c = Cipher.getInstance("AES/GCM/NoPadding"); c.init(Cipher.ENCRYPT_MODE, key())
            val out = c.iv + c.doFinal(v.toByteArray())
            prefs.edit().putString(k, Base64.encodeToString(out, Base64.NO_WRAP)).apply()
        } catch (_: Exception) {}
    }

    fun get(k: String): String? = try {
        prefs.getString(k, null)?.let {
            val b = Base64.decode(it, Base64.NO_WRAP)
            val c = Cipher.getInstance("AES/GCM/NoPadding"); c.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, b, 0, 12))
            String(c.doFinal(b, 12, b.size - 12))
        }
    } catch (_: Exception) { null }

    fun delete(k: String) { prefs.edit().remove(k).apply() }
}
