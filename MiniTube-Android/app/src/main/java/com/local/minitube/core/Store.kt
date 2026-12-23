// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.core

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.io.File

/** Application context + a main-thread scope that lives as long as the process. */
object Ctx {
    lateinit var app: Application
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
}

object Lang { @Volatile var current = "vi" }
/** Vietnamese text is the key; English comes from the table in L10n.kt. */
fun L(s: String): String = if (Lang.current == "en") L10n.en[s] ?: s else s

@Serializable
data class Settings(
    val lang: String = "vi",
    val theme: Int = 0,                 // 0 system, 1 light, 2 dark
    val maxQuality: Int = 1080,         // 0 = auto (no cap)
    val rate: Double = 1.0,
    val autoplay: Boolean = true,
    val backgroundAudio: Boolean = true,
    val pip: Boolean = true,            // picture in picture: button + auto-start when leaving the app
    val sponsorBlock: Boolean = true,
    val subtitleLang: String = "",      // "" = off, otherwise language code (vi, en, ...)
    val cellularQuality: Int = 480,
    val downloadKbps: Int = 2000,
    val hideUnder60: Boolean = true,    // hides very short clips (Shorts-like)
    val chips: List<Chip> = listOf(
        Chip(name = "Thiếu nhi", query = "hoạt hình thiếu nhi"),
        Chip(name = "Nhạc", query = "nhạc thiếu nhi vui nhộn"),
        Chip(name = "Học tập", query = "học tiếng anh cho bé"),
        Chip(name = "Khoa học", query = "khoa học vui cho trẻ em"),
        Chip(name = "Game", query = "minecraft việt nam"),
        Chip(name = "Phim", query = "phim hoạt hình lồng tiếng"),
    ),
)

@Serializable
private data class Library(
    val settings: Settings = Settings(),
    val history: List<HistoryEntry> = emptyList(),
    val subs: List<ChannelItem> = emptyList(),
    val playlists: List<Playlist> = listOf(Playlist(id = "watchlater", name = "Xem sau")),
    val downloads: List<DownloadEntry> = emptyList(),
)

object Persist {
    val dir: File get() = Ctx.app.filesDir
    inline fun <reified T> load(name: String): T? = try {
        val f = File(dir, name)
        if (f.exists()) Js.codec.decodeFromString<T>(f.readText()) else null
    } catch (e: Exception) { null }

    inline fun <reified T> save(v: T, name: String) {
        try {
            val tmp = File(dir, "$name.tmp")
            tmp.writeText(Js.codec.encodeToString(v))
            tmp.renameTo(File(dir, name))
        } catch (_: Exception) {}
    }
}

/** Everything the user keeps on the device. State is Compose snapshot state so screens update on their own. */
object AppStore {
    var settings by mutableStateOf(Settings()); private set
    var history by mutableStateOf(listOf<HistoryEntry>()); private set
    var subs by mutableStateOf(listOf<ChannelItem>()); private set
    var playlists by mutableStateOf(listOf<Playlist>()); private set
    var downloads by mutableStateOf(listOf<DownloadEntry>()); private set
    private var pending: Job? = null

    fun load() {
        val lib = Persist.load<Library>("library.json") ?: Library()
        settings = lib.settings; history = lib.history; subs = lib.subs; playlists = lib.playlists; downloads = lib.downloads
        if (playlists.none { it.id == "watchlater" }) playlists = listOf(Playlist(id = "watchlater", name = "Xem sau")) + playlists
        Lang.current = settings.lang
    }

    private fun save() {
        pending?.cancel()
        pending = Ctx.scope.launch { delay(600); flush() }
    }

    fun flush() {
        pending?.cancel()
        val lib = Library(settings, history, subs, playlists, downloads)
        Ctx.scope.launch(Dispatchers.IO) { synchronized(this@AppStore) { Persist.save(lib, "library.json") } }
    }

    fun updateSettings(f: (Settings) -> Settings) {
        val n = f(settings)
        if (n == settings) return
        Lang.current = n.lang
        settings = n; save()
    }
    fun replaceHistory(h: List<HistoryEntry>) { history = h; save() }
    fun replaceSubs(s: List<ChannelItem>) { subs = s; save() }
    fun replacePlaylists(p: List<Playlist>) { playlists = p; save() }
    fun updateDownloads(f: (List<DownloadEntry>) -> List<DownloadEntry>) { downloads = f(downloads); save() }

    // history / progress
    fun touchHistory(v: VideoItem) {
        val old = history.firstOrNull { it.id == v.id }
        val pos = old?.position ?: 0.0
        replaceHistory((listOf(HistoryEntry(v, System.currentTimeMillis(), pos)) + history.filter { it.id != v.id }).take(300))
    }
    fun setPosition(id: String, pos: Double) {
        if (history.none { it.id == id }) return
        history = history.map { if (it.id == id) it.copy(position = pos) else it }; save()
    }
    fun position(id: String): Double = history.firstOrNull { it.id == id }?.position ?: 0.0
    val continueWatching: List<HistoryEntry>
        get() = history.filter { it.position > 15 && (it.video.duration == 0 || it.video.duration - it.position > 20) && !it.video.live }

    // subscriptions
    fun isSub(id: String) = subs.any { it.id == id }
    fun toggleSub(ch: ChannelItem) { replaceSubs(if (isSub(ch.id)) subs.filter { it.id != ch.id } else subs + ch) }

    // playlists
    fun createPlaylist(name: String): Playlist { val p = Playlist(name = name); replacePlaylists(playlists + p); return p }
    fun add(v: VideoItem, pid: String) {
        replacePlaylists(playlists.map { if (it.id == pid && it.videos.none { x -> x.id == v.id }) it.copy(videos = it.videos + v) else it })
    }
    fun remove(vid: String, pid: String) {
        replacePlaylists(playlists.map { if (it.id == pid) it.copy(videos = it.videos.filter { x -> x.id != vid }) else it })
    }
    fun movePlaylistVideo(pid: String, from: Int, to: Int) {
        replacePlaylists(playlists.map {
            if (it.id != pid || from !in it.videos.indices || to !in it.videos.indices) it
            else it.copy(videos = it.videos.toMutableList().apply { add(to, removeAt(from)) })
        })
    }

    fun importSubscriptions(csv: String): Int {
        var n = 0
        val list = subs.toMutableList()
        csv.lines().filter { it.isNotBlank() }.drop(1).forEach { line ->
            val cols = parseCSVLine(line)
            if (cols.size >= 3 && cols[0].startsWith("UC") && list.none { it.id == cols[0] }) { list += ChannelItem(id = cols[0], name = cols[2]); n++ }
        }
        replaceSubs(list)
        return n
    }
    private fun parseCSVLine(s: String): List<String> {
        val out = ArrayList<String>(); val cur = StringBuilder(); var q = false
        for (ch in s) { if (ch == '"') q = !q else if (ch == ',' && !q) { out += cur.toString(); cur.clear() } else cur.append(ch) }
        out += cur.toString(); return out
    }
}
