// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException

data class Comment(
    val id: String,
    val author: String,
    val avatar: String?,
    val text: String,
    val published: String,
    val likes: String,
    val replyCount: Int,
    val repliesToken: String?,
    val isReply: Boolean = false,
    val byCreator: Boolean = false,
)

data class CommentSort(val title: String, val token: String, val selected: Boolean)

data class CommentPage(val comments: List<Comment> = emptyList(), val next: String? = null, val total: String? = null, val sorts: List<CommentSort> = emptyList())

/** Reads the `next` answer for comments: thread/reply view-models point (by key) at `commentEntityPayload` mutations in `frameworkUpdates`. */
object CommentParser {
    fun parse(root: J): CommentPage {
        val payloads = HashMap<String, J>()
        for (m in dig(root, "frameworkUpdates", "entityBatchUpdate", "mutations").objs()) {
            val key = m["entityKey"].str(); val p = dig(m, "payload", "commentEntityPayload").obj()
            if (key != null && p != null) payloads[key] = p
        }

        fun make(vm: J, repliesToken: String?, reply: Boolean): Comment? {
            val key = vm["commentKey"].str() ?: return null
            val p = payloads[key] ?: return null
            val props = p["properties"].obj() ?: emptyMap()
            val author = p["author"].obj() ?: emptyMap()
            val tb = p["toolbar"].obj() ?: emptyMap()
            val text = dig(props, "content", "content").str() ?: ""
            if (text.isEmpty()) return null
            val av = author["avatarThumbnailUrl"].str()?.takeIf { it.startsWith("https://") }
            return Comment(
                id = props["commentId"].str() ?: vm["commentId"].str() ?: key,
                author = author["displayName"].str() ?: "", avatar = av, text = text,
                published = props["publishedTime"].str() ?: "", likes = tb["likeCountNotliked"].str() ?: "",
                replyCount = (tb["replyCount"].str() ?: "").filter { it.isDigit() }.toIntOrNull() ?: 0,
                repliesToken = repliesToken, isReply = reply, byCreator = author["isCreator"].bool() ?: false,
            )
        }

        fun token(c: J): String? =
            dig(c, "continuationEndpoint", "continuationCommand", "token").str()
                ?: dig(c, "button", "buttonRenderer", "command", "continuationCommand", "token").str()

        val comments = ArrayList<Comment>(); var next: String? = null; var total: String? = null; val sorts = ArrayList<CommentSort>()
        for (e in root["onResponseReceivedEndpoints"].objs()) {
            val action = (e["reloadContinuationItemsCommand"] ?: e["appendContinuationItemsAction"]).obj() ?: continue
            for (it in action["continuationItems"].objs()) {
                val h = it["commentsHeaderRenderer"].obj()
                val th = it["commentThreadRenderer"].obj()
                val vm = it["commentViewModel"].obj()
                val ci = it["continuationItemRenderer"].obj()
                when {
                    h != null -> {
                        dig(h, "countText", "runs").objs().firstOrNull()?.get("text").str()?.let { total = it }
                        for (s in dig(h, "sortMenu", "sortFilterSubMenuRenderer", "subMenuItems").objs()) {
                            val title = s["title"].str(); val t = dig(s, "serviceEndpoint", "continuationCommand", "token").str()
                            if (title != null && t != null) sorts += CommentSort(title, t, s["selected"].bool() ?: false)
                        }
                    }
                    th != null -> {
                        val tvm = dig(th, "commentViewModel", "commentViewModel").obj() ?: continue
                        var rt: String? = null
                        for (c in dig(th, "replies", "commentRepliesRenderer", "contents").objs()) {
                            c["continuationItemRenderer"].obj()?.let { r -> token(r)?.let { rt = it } }
                        }
                        make(tvm, rt, false)?.let { comments += it }
                    }
                    vm != null -> make(vm, null, true)?.let { comments += it }
                    ci != null -> token(ci)?.let { next = it }
                }
            }
        }
        val seen = HashSet<String>()
        return CommentPage(comments.filter { seen.add(it.id) }, next, total, sorts)
    }
}

/** first page of comments of a video (null token = comments are turned off) */
suspend fun InnerTube.commentsStart(videoId: String): String? {
    val r = webCall("next", mapOf("videoId" to videoId))
    for (c in dig(r, "contents", "twoColumnWatchNextResults", "results", "results", "contents").objs()) {
        val sec = c["itemSectionRenderer"].obj() ?: continue
        if (sec["sectionIdentifier"] != "comment-item-section") continue
        for (x in sec["contents"].objs()) {
            x["continuationItemRenderer"].obj()?.let { cr -> dig(cr, "continuationEndpoint", "continuationCommand", "token").str()?.let { return it } }
        }
    }
    return null
}

suspend fun InnerTube.comments(token: String): CommentPage = CommentParser.parse(webCall("next", mapOf("continuation" to token)))

class CommentsModel(private val videoId: String) {
    var items by mutableStateOf(listOf<Comment>()); private set
    var total by mutableStateOf<String?>(null); private set
    var sorts by mutableStateOf(listOf<CommentSort>()); private set
    var loading by mutableStateOf(false); private set
    var error by mutableStateOf<String?>(null); private set
    var disabled by mutableStateOf(false); private set
    val replies = mutableStateMapOf<String, List<Comment>>()
    val replyLoading = mutableStateMapOf<String, Boolean>()
    private val replyNext = HashMap<String, String?>()
    private var next: String? = null
    private var started = false

    suspend fun start() {
        if (started) return
        started = true
        loading = true
        try {
            val t = InnerTube.commentsStart(videoId)
            if (t == null) disabled = true else load(t, true)
        } catch (e: CancellationException) { started = false; throw e
        } catch (e: Exception) { error = e.message; started = false
        } finally { loading = false }
    }

    suspend fun pick(s: CommentSort) {
        if (s.selected) return
        loading = true
        try { load(s.token, true) } catch (e: CancellationException) { throw e } catch (e: Exception) { error = e.message } finally { loading = false }
    }

    suspend fun loadMore(after: Comment) {
        val n = next ?: return
        if (loading || items.takeLast(3).none { it.id == after.id }) return
        loading = true
        try { load(n, false) } catch (e: CancellationException) { throw e } catch (e: Exception) { next = null } finally { loading = false }
    }

    private suspend fun load(token: String, replace: Boolean) {
        val p = InnerTube.comments(token)
        error = null
        if (replace) { items = emptyList(); next = null }
        val have = items.map { it.id }.toHashSet()
        items = items + p.comments.filter { it.id !in have }
        next = p.next
        p.total?.let { total = it }
        if (p.sorts.isNotEmpty()) sorts = p.sorts
        if (items.isEmpty() && replace) error = L("Chưa có bình luận nào")
    }

    suspend fun toggleReplies(c: Comment) { if (replies[c.id] != null) collapse(c) else loadReplies(c) }
    suspend fun loadReplies(c: Comment) {
        val t = (if (replyNext.containsKey(c.id)) replyNext[c.id] else c.repliesToken) ?: return
        if (replyLoading[c.id] == true) return
        replyLoading[c.id] = true
        try {
            val p = InnerTube.comments(t)
            replies[c.id] = (replies[c.id] ?: emptyList()) + p.comments
            replyNext[c.id] = p.next
        } catch (e: CancellationException) { throw e } catch (_: Exception) {
        } finally { replyLoading.remove(c.id) }
    }
    fun hasMoreReplies(c: Comment) = replyNext[c.id] != null
    fun collapse(c: Comment) { replies.remove(c.id); replyNext.remove(c.id) }
}
