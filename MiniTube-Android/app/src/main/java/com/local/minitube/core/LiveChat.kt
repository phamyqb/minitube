// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

data class ChatMessage(
    val id: String,
    val author: String,
    val avatar: String?,
    val text: String,
    val owner: Boolean = false,
    val moderator: Boolean = false,
    val member: Boolean = false,
    val amount: String? = null,       // Super Chat
)

data class ChatBatch(val messages: List<ChatMessage> = emptyList(), val next: String? = null, val delayMs: Long = 3000)

object LiveChatParser {
    fun runs(o: Any?): String {
        val m = o.obj() ?: return ""
        m["simpleText"].str()?.let { return it }
        val sb = StringBuilder()
        for (r in m["runs"].objs()) {
            val t = r["text"].str()
            if (t != null) sb.append(t)
            else r["emoji"].obj()?.let { e -> if (e["isCustomEmoji"].bool() != true) e["emojiId"].str()?.let { sb.append(it) } }
        }
        return sb.toString()
    }

    fun parse(root: J): ChatBatch {
        val lc = dig(root, "continuationContents", "liveChatContinuation").obj() ?: emptyMap()
        var next: String? = null; var delayMs = 3000L
        lc["continuations"].objs().firstOrNull()?.let { c ->
            for (k in listOf("invalidationContinuationData", "timedContinuationData", "reloadContinuationData")) {
                val d = c[k].obj() ?: continue
                val t = d["continuation"].str() ?: continue
                next = t; delayMs = ((d["timeoutMs"].int() ?: 3000).coerceIn(1500, 10_000)).toLong(); break
            }
        }
        val msgs = ArrayList<ChatMessage>()
        for (a in lc["actions"].objs()) {
            val item = dig(a, "addChatItemAction", "item").obj() ?: continue
            item["liveChatTextMessageRenderer"].obj()?.let { r -> make(r, false)?.let { msgs += it } }
                ?: item["liveChatPaidMessageRenderer"].obj()?.let { r -> make(r, true)?.let { msgs += it } }
        }
        return ChatBatch(msgs, next, delayMs)
    }

    private fun make(r: J, paid: Boolean): ChatMessage? {
        val id = r["id"].str() ?: return null
        val text = runs(r["message"])
        val amount = if (paid) runs(r["purchaseAmountText"]) else null
        if (text.isEmpty() && amount == null) return null
        var owner = false; var mod = false; var member = false
        for (bd in r["authorBadges"].objs()) {
            val br = bd["liveChatAuthorBadgeRenderer"].obj() ?: continue
            when (dig(br, "icon", "iconType").str()) {
                "OWNER" -> owner = true
                "MODERATOR" -> mod = true
                else -> if (br["customThumbnail"] != null) member = true
            }
        }
        val avatar = dig(r, "authorPhoto", "thumbnails").objs().firstOrNull()?.get("url").str()?.takeIf { it.startsWith("https://") }
        return ChatMessage(id, runs(r["authorName"]), avatar, text, owner, mod, member, amount)
    }
}

/** first chat continuation of a live video (null: no chat, or it is a finished stream's replay) */
suspend fun InnerTube.liveChatStart(videoId: String): String? = try {
    val r = webCall("next", mapOf("videoId" to videoId))
    val lc = dig(r, "contents", "twoColumnWatchNextResults", "conversationBar", "liveChatRenderer").obj()
    if (lc == null || lc["isReplay"].bool() == true) null
    else lc["continuations"].objs().firstOrNull()?.let { dig(it, "reloadContinuationData", "continuation").str() }
} catch (e: CancellationException) { throw e } catch (_: Exception) { null }

suspend fun InnerTube.liveChat(token: String): ChatBatch = LiveChatParser.parse(webCall("live_chat/get_live_chat", mapOf("continuation" to token)))

/** read-only live chat poller */
class LiveChatModel {
    var messages by mutableStateOf(listOf<ChatMessage>()); private set
    var status by mutableStateOf<String?>(null); private set
    private var job: Job? = null

    fun start(token: String) {
        if (job != null) return
        job = Ctx.scope.launch {
            var cont: String? = token
            var failures = 0
            while (isActive) {
                val c = cont ?: break
                try {
                    val b = InnerTube.liveChat(c)
                    failures = 0; status = null
                    append(b.messages)
                    cont = b.next
                    if (cont == null) status = L("Chat đã kết thúc")
                    delay(b.delayMs)
                } catch (e: CancellationException) { throw e
                } catch (e: Exception) {
                    failures += 1
                    if (failures > 4) { status = L("Mất kết nối chat"); break }
                    delay(3000)
                }
            }
        }
    }
    fun stop() { job?.cancel(); job = null }
    fun reset() { stop(); messages = emptyList(); status = null }

    private fun append(new: List<ChatMessage>) {
        if (new.isEmpty()) return
        val have = messages.takeLast(300).map { it.id }.toHashSet()
        messages = (messages + new.filter { it.id !in have }).takeLast(300)
    }
}
