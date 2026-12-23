// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.core

import kotlinx.serialization.Serializable
import java.text.Normalizer
import java.util.UUID

@Serializable
data class VideoItem(
    val id: String,
    val title: String,
    val channel: String = "",
    val channelId: String = "",
    val duration: Int = 0,          // seconds, 0 = unknown
    val viewsText: String = "",
    val publishedText: String = "",
    val live: Boolean = false,
    val watchedPct: Double = 0.0,   // 0...100, from a signed-in account feed
) {
    val thumb: String get() = "https://i.ytimg.com/vi/$id/mqdefault.jpg"
    /** 1280x720 16:9 (no letterbox). Missing on some old videos: the thumbnail view falls back to [thumb]. */
    val thumbHQ: String get() = "https://i.ytimg.com/vi/$id/hq720.jpg"
    val shareURL: String get() = "https://youtu.be/$id"
    val subtitleLine: String get() = listOf(channel, viewsText, publishedText).filter { it.isNotEmpty() }.joinToString(" · ")

    companion object {
        fun isValidId(s: String): Boolean =
            s.length == 11 && s.all { it in '0'..'9' || it in 'A'..'Z' || it in 'a'..'z' || it == '-' || it == '_' }
    }
}

@Serializable
data class ChannelItem(
    val id: String,                 // UC… browse id
    val name: String,
    val avatar: String? = null,
    val handle: String = "",
    val subsText: String = "",
)

data class Chapter(val start: Double, val title: String)

data class SponsorSegment(val start: Double, val end: Double)

data class PlayInfo(
    val id: String,
    val title: String,
    val channel: String,
    val channelId: String,
    val duration: Int,
    val description: String,
    val live: Boolean,
    val hls: String? = null,
    val fallbackVideo: String? = null,
    val fallbackAudio: String? = null,
    val chapters: List<Chapter> = emptyList(),
    val userAgent: String = "",
)

@Serializable
data class Playlist(val id: String = UUID.randomUUID().toString(), val name: String, val videos: List<VideoItem> = emptyList())

@Serializable
data class HistoryEntry(val video: VideoItem, val watchedAt: Long, val position: Double = 0.0) { val id: String get() = video.id }

@Serializable
data class DownloadEntry(val video: VideoItem, val done: Boolean = false) { val id: String get() = video.id }

@Serializable
data class Chip(val id: String = UUID.randomUUID().toString(), val name: String, val query: String)

class AppError(message: String) : Exception(message)

/** Relative time ("3 ngày trước", "2 weeks ago") -> seconds, for ordering the subscription feed */
fun relativeAgeSeconds(s: String): Double {
    val low = s.lowercase()
    val n = low.filter { it.isDigit() }.toDoubleOrNull() ?: 1.0
    val units = listOf("giây" to 1.0, "second" to 1.0, "phút" to 60.0, "minute" to 60.0, "giờ" to 3600.0, "hour" to 3600.0,
        "ngày" to 86400.0, "day" to 86400.0, "tuần" to 604800.0, "week" to 604800.0, "tháng" to 2_592_000.0, "month" to 2_592_000.0,
        "năm" to 31_536_000.0, "year" to 31_536_000.0)
    for ((k, v) in units) if (low.contains(k)) return n * v
    return 1e12
}

/** lowercase, diacritics removed (đ -> d): used for banned-word matching */
val String.folded: String
    get() {
        val s = replace("đ", "d").replace("Đ", "D")
        return Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").lowercase()
    }

fun formatDuration(s: Int): String {
    val h = s / 3600; val m = (s % 3600) / 60; val sec = s % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, sec) else "%d:%02d".format(m, sec)
}

/** playback speed as "1x", "1.25x" */
fun rateLabel(r: Double): String = (if (r == r.toLong().toDouble()) r.toLong().toString() else r.toString().trimEnd('0')) + "x"
