package com.local.minitube.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ParserTest {
    private fun parse(json: String) = Parser.parse(Js.parse(json))

    @Test fun videoRendererAndContinuation() {
        val p = parse("""
        {"contents":{"sectionListRenderer":{"contents":[
          {"itemSectionRenderer":{"contents":[
            {"videoRenderer":{"videoId":"dQw4w9WgXcQ","title":{"runs":[{"text":"Never"},{"text":" Gonna"}]},
              "ownerText":{"runs":[{"text":"Rick","navigationEndpoint":{"browseEndpoint":{"browseId":"UCuAXFkgsw1L7xaCfnd5JJOw"}}}]},
              "lengthText":{"simpleText":"3:33"},"shortViewCountText":{"simpleText":"1,5 Tr lượt xem"},"publishedTimeText":{"simpleText":"15 năm trước"}}},
            {"adSlotRenderer":{"videoId":"AAAAAAAAAAA"}},
            {"reelShelfRenderer":{"items":[{"videoRenderer":{"videoId":"BBBBBBBBBBB","title":{"simpleText":"short"}}}]}},
            {"videoRenderer":{"videoId":"CCCCCCCCCCC","title":{"simpleText":"a short"},
              "navigationEndpoint":{"commandMetadata":{"webCommandMetadata":{"url":"/shorts/CCCCCCCCCCC"}}}}}
          ]}},
          {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"NEXT"}}}}
        ]}}}
        """.trimIndent())
        assertEquals(listOf("dQw4w9WgXcQ"), p.videos.map { it.id })
        val v = p.videos[0]
        assertEquals("Never Gonna", v.title)
        assertEquals("Rick", v.channel)
        assertEquals("UCuAXFkgsw1L7xaCfnd5JJOw", v.channelId)
        assertEquals(213, v.duration)
        assertEquals("NEXT", p.next)
    }

    @Test fun lockupLiveAndShortsBadge() {
        val p = parse("""
        {"items":[
          {"lockupViewModel":{"contentId":"EEEEEEEEEEE","contentType":"LOCKUP_CONTENT_TYPE_VIDEO",
            "contentImage":{"thumbnailViewModel":{"overlays":[{"thumbnailBadgeViewModel":{"text":"TRỰC TIẾP","badgeStyle":"THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE"}}]}},
            "metadata":{"lockupMetadataViewModel":{"title":{"content":"Live now"},"image":{},
              "metadata":{"contentMetadataViewModel":{"metadataRows":[
                {"metadataParts":[{"text":{"content":"Channel X"}}]},
                {"metadataParts":[{"text":{"content":"1,2 N đang xem"}}]}]}}}}}},
          {"lockupViewModel":{"contentId":"FFFFFFFFFFF","contentType":"LOCKUP_CONTENT_TYPE_PLAYLIST",
            "metadata":{"lockupMetadataViewModel":{"title":{"content":"A playlist"}}}}}
        ]}
        """.trimIndent())
        assertEquals(1, p.videos.size)
        assertTrue(p.videos[0].live)
        assertEquals("Channel X", p.videos[0].channel)
    }

    @Test fun channelRenderer() {
        val p = parse("""{"channelRenderer":{"channelId":"UC123","title":{"simpleText":"Kênh"},"subscriberCountText":{"simpleText":"@kenh"},
            "videoCountText":{"simpleText":"10 N người đăng ký"},"thumbnail":{"thumbnails":[{"url":"//yt3.ggpht.com/a"}]}}}""")
        val c = p.channels.single()
        assertEquals("@kenh", c.handle)
        assertEquals("10 N người đăng ký", c.subsText)
        assertEquals("https://yt3.ggpht.com/a", c.avatar)
    }

    @Test fun chapters() {
        val ch = InnerTube.chapters("Intro text\n0:00 Mở đầu\n1:05 - Phần hai\n(12:30) Kết\n")
        assertEquals(listOf(0.0, 65.0, 750.0), ch.map { it.start })
        assertEquals("Phần hai", ch[1].title)
        assertTrue(InnerTube.chapters("1:00 a\n2:00 b\n3:00 c").isEmpty())   // must start at 0:00
    }

    @Test fun searchParams() {
        assertEquals("EgIQAQ==", InnerTube.searchParams(InnerTube.SearchFilter()))
        assertEquals("CAMSAhAC", InnerTube.searchParams(InnerTube.SearchFilter(sort = 3, channelsOnly = true)))
    }

    @Test fun helpers() {
        assertEquals("tieng viet dau", "Tiếng Việt Đâu".folded)
        assertEquals(3 * 86400.0, relativeAgeSeconds("3 ngày trước"), 0.0)
        assertEquals("1:02:03", formatDuration(3723))
        assertEquals("1.25x", rateLabel(1.25)); assertEquals("1x", rateLabel(1.0))
        assertNull(Parser.parse(Js.parse("""{"x":1}""")).next)
    }

    @Test fun comments() {
        val r = Js.parse("""
        {"frameworkUpdates":{"entityBatchUpdate":{"mutations":[{"entityKey":"k1","payload":{"commentEntityPayload":{
          "properties":{"commentId":"c1","content":{"content":"Hay quá"},"publishedTime":"2 ngày trước"},
          "author":{"displayName":"@an","avatarThumbnailUrl":"https://yt3/a","isCreator":true},
          "toolbar":{"likeCountNotliked":"12","replyCount":"3"}}}}]}},
         "onResponseReceivedEndpoints":[{"reloadContinuationItemsCommand":{"continuationItems":[
          {"commentThreadRenderer":{"commentViewModel":{"commentViewModel":{"commentKey":"k1"}},
            "replies":{"commentRepliesRenderer":{"contents":[{"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"R"}}}}]}}}},
          {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"MORE"}}}}]}}]}
        """.trimIndent()).obj()!!
        val p = CommentParser.parse(r)
        val c = p.comments.single()
        assertEquals("Hay quá", c.text); assertEquals(3, c.replyCount); assertEquals("R", c.repliesToken); assertTrue(c.byCreator)
        assertEquals("MORE", p.next)
    }
}
