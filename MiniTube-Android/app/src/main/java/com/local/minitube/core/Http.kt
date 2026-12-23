// SPDX-License-Identifier: GPL-3.0-only
package com.local.minitube.core

import kotlinx.coroutines.suspendCancellableCoroutine
import okhttp3.Call
import okhttp3.Callback
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

object Http {
    val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .addInterceptor { chain ->
            val r = chain.request()
            chain.proceed(if (r.header("Accept-Language") == null) r.newBuilder().header("Accept-Language", "vi-VN,vi;q=0.9,en;q=0.8").build() else r)
        }
        .build()

    private val jsonType = "application/json".toMediaType()

    class Result(val status: Int, val body: String)

    suspend fun get(url: String, ua: String, headers: Map<String, String> = emptyMap()): Result {
        val b = Request.Builder().url(url).header("User-Agent", ua)
        headers.forEach { (k, v) -> b.header(k, v) }
        return client.newCall(b.build()).await()
    }

    suspend fun postJson(url: String, body: Any?, headers: Map<String, String>): Result {
        val b = Request.Builder().url(url).post(Js.encode(body).toRequestBody(jsonType))
        headers.forEach { (k, v) -> b.header(k, v) }
        return client.newCall(b.build()).await()
    }

    /** Cancels the HTTP call when the coroutine is cancelled. */
    suspend fun Call.await(): Result = suspendCancellableCoroutine { cont ->
        cont.invokeOnCancellation { cancel() }
        enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) { if (!cont.isCancelled) cont.resumeWithException(e) }
            override fun onResponse(call: Call, response: Response) {
                val r = try { response.use { Result(it.code, it.body?.string() ?: "") } } catch (e: IOException) {
                    if (!cont.isCancelled) cont.resumeWithException(e); return
                }
                cont.resume(r)
            }
        })
    }
}
