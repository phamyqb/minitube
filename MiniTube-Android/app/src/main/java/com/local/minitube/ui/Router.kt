// SPDX-License-Identifier: GPL-3.0-only
package com.local.minitube.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.local.minitube.core.ChannelItem
import java.util.UUID

/** Screens pushed on top of a tab. */
sealed class Route {
    val key: String = UUID.randomUUID().toString()
    class Channel(val channel: ChannelItem) : Route()
    class History : Route()
    class PlaylistR(val id: String) : Route()
    class Downloads : Route()
    class Subscriptions : Route()
    class Feed(val title: String, val browseId: String) : Route()
    class KidsSettings : Route()
    class Chips : Route()
}

/** Bottom tabs, each with its own back stack; the Home header hands a query to the Search tab. */
object Router {
    var tab by mutableIntStateOf(0)
    var query by mutableStateOf<String?>(null)
    val stacks = List(4) { mutableStateListOf<Route>() }

    fun push(r: Route) { stacks[tab].add(r) }
    fun pop(): Boolean {
        val s = stacks[tab]
        if (s.isEmpty()) return false
        s.removeAt(s.lastIndex); return true
    }
    fun select(t: Int) { if (t == tab) stacks[t].clear() else tab = t }
}
