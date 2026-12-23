// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.serialization.Serializable
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.UUID
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

@Serializable
data class KidsConfig(
    val enabled: Boolean = false,
    val pinHash: String = "",
    val salt: String = "",
    val dailyMinutes: Int = 60,          // 0 = unlimited
    val scheduleOn: Boolean = false,
    val startHour: Int = 7,
    val endHour: Int = 20,
    val eyeBreakMin: Int = 20,           // 0 = off
    val approvedOnly: Boolean = false,
    val approved: List<ChannelItem> = emptyList(),
    val banned: List<String> = emptyList(),
    val safety: Boolean = true,
    val daily: Map<String, Int> = emptyMap(),     // yyyy-MM-dd -> seconds watched
    val bonusToday: Map<String, Int> = emptyMap(),
    val recent: List<VideoItem> = emptyList(),
)

enum class KidsLock { LIMIT, SCHEDULE }

object Kids {
    var cfg by mutableStateOf(KidsConfig()); private set
    var parentUntil by mutableLongStateOf(0L); private set
    var eyeBreak by mutableStateOf(false); private set
    /** bumped every 30 s by the root screen so time-based locks are re-evaluated */
    var clock by mutableLongStateOf(System.currentTimeMillis())
    private var streak = 0
    private val prefs by lazy { Ctx.app.getSharedPreferences("pin", 0) }

    fun load() {
        Persist.load<KidsConfig>("kids.json")?.let { cfg = it }
        applySafety()
    }

    fun update(f: (KidsConfig) -> KidsConfig) {
        cfg = f(cfg)
        Persist.save(cfg, "kids.json")
        applySafety()
    }

    private fun applySafety() { InnerTube.safety = cfg.enabled && cfg.safety }

    fun dayKey(d: Date = Date()): String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(d)

    // PIN
    private fun hash(pin: String, salt: String): String =
        MessageDigest.getInstance("SHA-256").digest((salt + pin).toByteArray()).joinToString("") { "%02x".format(it) }
    fun setPin(pin: String) { val salt = UUID.randomUUID().toString(); update { it.copy(salt = salt, pinHash = hash(pin, salt)) } }
    val hasPin: Boolean get() = cfg.pinHash.isNotEmpty()

    /** 5 wrong PINs in a row lock entry for 30 s, doubling each further miss (max 15 min); survives app restarts */
    val pinLockRemaining: Int
        get() = max(0, ceil((prefs.getLong("lockedUntil", 0) - System.currentTimeMillis()) / 1000.0).toInt())

    fun verify(pin: String): Boolean {
        if (pinLockRemaining > 0) return false
        if (hash(pin, cfg.salt) == cfg.pinHash) { prefs.edit().putInt("fails", 0).apply(); return true }
        val fails = prefs.getInt("fails", 0) + 1
        val e = prefs.edit().putInt("fails", fails)
        if (fails >= 5) {
            val wait = min(900.0, 30.0 * (1 shl min(fails - 5, 5)))
            e.putLong("lockedUntil", System.currentTimeMillis() + (wait * 1000).toLong())
        }
        e.apply()
        return false
    }
    val parentActive: Boolean get() = !cfg.enabled || parentUntil > System.currentTimeMillis()
    fun unlockParent(minutes: Int = 5) { parentUntil = System.currentTimeMillis() + minutes * 60_000L }
    fun lockParent() { parentUntil = 0 }

    // time accounting
    val todaySeconds: Int get() = cfg.daily[dayKey()] ?: 0
    val limitSeconds: Int get() = cfg.dailyMinutes * 60 + (cfg.bonusToday[dayKey()] ?: 0)
    val remainingSeconds: Int? get() = if (cfg.dailyMinutes > 0) max(0, limitSeconds - todaySeconds) else null
    fun addBonus(minutes: Int) {
        val k = dayKey()
        update { it.copy(bonusToday = mapOf(k to (it.bonusToday[k] ?: 0) + minutes * 60)) }
    }

    val lock: KidsLock?
        get() {
            @Suppress("UNUSED_VARIABLE") val tick = clock      // read so Compose re-evaluates as time passes
            if (!cfg.enabled) return null
            if (cfg.scheduleOn) {
                val h = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
                val inside = if (cfg.startHour <= cfg.endHour) h >= cfg.startHour && h < cfg.endHour else h >= cfg.startHour || h < cfg.endHour
                if (!inside) return KidsLock.SCHEDULE
            }
            if (cfg.dailyMinutes > 0 && todaySeconds >= limitSeconds) return KidsLock.LIMIT
            return null
        }

    /** one second of playback */
    fun tick() {
        if (!cfg.enabled) return
        val k = dayKey()
        val daily = cfg.daily.toMutableMap()
        daily[k] = (daily[k] ?: 0) + 1
        if (daily.size > 14) daily.keys.sorted().dropLast(14).forEach { daily.remove(it) }
        // written every second: keep it in memory and persist every 10 s
        cfg = cfg.copy(daily = daily)
        if ((daily[k] ?: 0) % 10 == 0) Persist.save(cfg, "kids.json")
        streak += 1
        if (cfg.eyeBreakMin > 0 && streak >= cfg.eyeBreakMin * 60) { eyeBreak = true; streak = 0 }
    }
    fun endBreak() { eyeBreak = false; streak = 0 }

    // filtering
    fun allowed(v: VideoItem): Boolean {
        if (!cfg.enabled) return true
        if (cfg.approvedOnly && cfg.approved.none { it.id == v.channelId }) return false
        val hay = (v.title + " " + v.channel).folded
        return cfg.banned.none { it.isNotEmpty() && hay.contains(it.folded) }
    }
    fun filter(vs: List<VideoItem>): List<VideoItem> = if (cfg.enabled) vs.filter(::allowed) else vs
    fun allowedQuery(q: String): Boolean {
        if (!cfg.enabled) return true
        val f = q.folded
        return cfg.banned.none { it.isNotEmpty() && f.contains(it.folded) }
    }
    fun noteWatched(v: VideoItem) {
        if (!cfg.enabled) return
        update { it.copy(recent = (listOf(v) + it.recent.filter { x -> x.id != v.id }).take(200)) }
    }
}
