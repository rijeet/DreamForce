package com.dreamforce.dream_force

import android.content.Context
import com.chuckerteam.chucker.api.ChuckerInterceptor
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.json.JSONObject

// Chucker observes a local metadata mirror of Dart's real HTTP exchange.
// The terminal interceptor never opens a network connection.
object NetworkInspector {
    private var client: OkHttpClient? = null

    fun record(context: Context, values: Map<*, *>) {
        try {
            val http = client ?: OkHttpClient.Builder()
                .addInterceptor(ChuckerInterceptor(context))
                .addInterceptor(Interceptor { chain ->
                    val request = chain.request()
                    val status = request.tag(Inspection::class.java)!!
                    val summary = JSONObject()
                        .put("source", "Flutter HTTP metadata mirror")
                        .put("elapsedMs", status.elapsed)
                        .put("networkError", status.failed)
                    Response.Builder()
                        .request(request)
                        .protocol(okhttp3.Protocol.HTTP_1_1)
                        .code(status.code)
                        .message(if (status.failed) "Network error" else "Recorded")
                        .body(summary.toString().toResponseBody("application/json".toMediaType()))
                        .build()
                }).build().also { client = it }
            val method = values["method"] as? String ?: return
            val url = values["url"] as? String ?: return
            val code = (values["status"] as? Number)?.toInt() ?: 599
            val elapsed = (values["elapsedMs"] as? Number)?.toLong() ?: 0L
            val failed = values["failed"] as? Boolean ?: false
            val body = if (method in setOf("POST", "PUT", "PATCH")) "".toRequestBody() else null
            val request = Request.Builder().url(url).method(method, body)
                .tag(Inspection::class.java, Inspection(code, elapsed, failed)).build()
            http.newCall(request).enqueue(object : okhttp3.Callback {
                override fun onFailure(call: okhttp3.Call, e: java.io.IOException) = Unit
                override fun onResponse(call: okhttp3.Call, response: Response) { response.close() }
            })
        } catch (_: Exception) {
            // Inspection must never interrupt the application.
        }
    }

    private data class Inspection(val code: Int, val elapsed: Long, val failed: Boolean)
}
