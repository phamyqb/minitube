// SPDX-License-Identifier: GPL-3.0-only
package com.local.minitube

import android.app.Application
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import com.local.minitube.core.Account
import com.local.minitube.core.AppStore
import com.local.minitube.core.Ctx
import com.local.minitube.core.Downloads
import com.local.minitube.core.Http
import com.local.minitube.core.InnerTube
import com.local.minitube.core.Kids
import com.local.minitube.player.PlayerModel
import kotlinx.coroutines.launch

class MiniTubeApp : Application(), SingletonImageLoader.Factory {
    override fun onCreate() {
        super.onCreate()
        Ctx.app = this
        AppStore.load()
        Kids.load()
        Account.load()
        InnerTube.loadIdentity()
        Downloads.init(this)
        Downloads.validate()
        PlayerModel.init(this)
        Ctx.scope.launch { InnerTube.warmup() }
    }

    override fun newImageLoader(context: PlatformContext): ImageLoader =
        ImageLoader.Builder(context).components { add(OkHttpNetworkFetcherFactory(callFactory = { Http.client })) }.build()
}
