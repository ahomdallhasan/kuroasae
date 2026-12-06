package com.kuroasae.app.kuroasae

import dev.maxrave.pipepipe.extractor.NewPipe as PipeNewPipe
import dev.maxrave.pipepipe.extractor.ServiceList as PipeServiceList
import dev.maxrave.pipepipe.extractor.downloader.CancellableCall
import dev.maxrave.pipepipe.extractor.downloader.Downloader as PipeDownloader
import dev.maxrave.pipepipe.extractor.downloader.Request as PipeRequest
import dev.maxrave.pipepipe.extractor.downloader.Response as PipeResponse
import dev.maxrave.pipepipe.extractor.exceptions.ReCaptchaException as PipeReCaptchaException
import dev.maxrave.pipepipe.extractor.services.youtube.YoutubeApiDecoder
import dev.maxrave.pipepipe.extractor.stream.StreamInfo as PipeStreamInfo
import okhttp3.OkHttpClient
import okhttp3.RequestBody.Companion.toRequestBody
import org.schabi.newpipe.extractor.NewPipe as BraveNewPipe
import org.schabi.newpipe.extractor.ServiceList as BraveServiceList
import org.schabi.newpipe.extractor.downloader.Downloader as BraveDownloader
import org.schabi.newpipe.extractor.downloader.Request as BraveRequest
import org.schabi.newpipe.extractor.downloader.Response as BraveResponse
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException as BraveReCaptchaException
import org.schabi.newpipe.extractor.stream.StreamInfo as BraveStreamInfo
import java.io.IOException
import java.util.concurrent.TimeUnit

object NewPipeBridge {
    private const val WEB_USER_AGENT =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

    @Volatile
    private var initialized = false

    private val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .connectTimeout(7, TimeUnit.SECONDS)
            .readTimeout(10, TimeUnit.SECONDS)
            .build()
    }

    private val faradayDecoder by lazy { FaradayDecoder(client) }

    @Synchronized
    fun ensureInitialized() {
        if (!initialized) {
            PipeNewPipe.init(PipeOkHttpDownloader(client))
            BraveNewPipe.init(BraveOkHttpDownloader(client))
            YoutubeApiDecoder.setLocalDecoder(faradayDecoder)
            initialized = true
        }
    }

    fun extractBestAudioUrl(videoId: String): Map<String, Any?>? {
        ensureInitialized()

        // Tier 1: PipePipe + Faraday QuickJS local decoder (SimpMusic Tier 1)
        YoutubeApiDecoder.setLocalDecoder(faradayDecoder)
        tryPipePipe(videoId, tierLabel = "Faraday QuickJS")?.let { return it }

        // Tier 2: PipePipe remote decoder at api.pipepipe.dev (SimpMusic Tier 2)
        YoutubeApiDecoder.setLocalDecoder(null)
        tryPipePipe(videoId, tierLabel = "PipePipe API")?.let { return it }

        // Tier 3: BravePipeExtractor fallback (SimpMusic Tier 3)
        return tryBravePipe(videoId)
    }

    private fun tryPipePipe(
        videoId: String,
        tierLabel: String,
    ): Map<String, Any?>? {
        return runCatching {
            val info = PipeStreamInfo.getInfo(
                PipeServiceList.YouTube,
                "https://music.youtube.com/watch?v=$videoId",
            )
            val candidates = info.audioStreams
                .filter { it.content.isNotEmpty() }
                .sortedWith(
                    compareByDescending<dev.maxrave.pipepipe.extractor.stream.AudioStream> {
                        val mime = it.format?.mimeType?.lowercase() ?: ""
                        if (mime.contains("mp4") || mime.contains("m4a")) 1 else 0
                    }.thenByDescending { it.averageBitrate },
                )
            for (c in candidates.take(2)) {
                if (isUrlPlayablePastOneMb(c.content)) {
                    return@runCatching mapOf(
                        "url" to c.content,
                        "mimeType" to (c.format?.mimeType ?: ""),
                        "bitrate" to c.averageBitrate,
                        "tier" to tierLabel,
                    )
                }
            }
            if (tierLabel == "Faraday QuickJS") faradayDecoder.invalidate()
            null
        }.getOrNull()
    }

    private fun tryBravePipe(videoId: String): Map<String, Any?>? {
        return runCatching {
            val braveInfo = BraveStreamInfo.getInfo(
                BraveServiceList.YouTube,
                "https://www.youtube.com/watch?v=$videoId",
            )
            val braveCandidates = braveInfo.audioStreams
                .filter { it.content.isNotEmpty() }
                .sortedWith(
                    compareByDescending<org.schabi.newpipe.extractor.stream.AudioStream> {
                        val mime = it.format?.mimeType?.lowercase() ?: ""
                        if (mime.contains("mp4") || mime.contains("m4a")) 1 else 0
                    }.thenByDescending { it.averageBitrate },
                )
            for (c in braveCandidates.take(2)) {
                if (isUrlPlayablePastOneMb(c.content)) {
                    return@runCatching mapOf(
                        "url" to c.content,
                        "mimeType" to (c.format?.mimeType ?: ""),
                        "bitrate" to c.averageBitrate,
                        "tier" to "BravePipe",
                    )
                }
            }
            null
        }.getOrNull()
    }

    /**
     * Verifies both byte 0 AND past the 1 MB (1,048,576) gate so any throttled/unsolved
     * stream that stops at ~1 minute is rejected immediately.
     */
    private fun isUrlPlayablePastOneMb(url: String): Boolean {
        val (okStart, totalSize) = probeRange(url, "bytes=0-255")
        if (!okStart) return false
        if (totalSize != null && totalSize > 1_100_000L) {
            val (okPast1Mb, _) = probeRange(url, "bytes=1048576-1048831")
            return okPast1Mb
        }
        return true
    }

    private fun probeRange(url: String, rangeHeader: String): Pair<Boolean, Long?> {
        return try {
            val req = okhttp3.Request.Builder()
                .url(url)
                .header("Range", rangeHeader)
                .build()
            client.newCall(req).execute().use { res ->
                val ok = res.code in 200..299
                val cr = res.header("Content-Range")
                val total = cr?.substringAfterLast('/')?.trim()?.toLongOrNull()
                ok to total
            }
        } catch (_: Exception) {
            false to null
        }
    }

    private class PipeOkHttpDownloader(
        private val httpClient: OkHttpClient,
    ) : PipeDownloader() {
        @Throws(IOException::class, PipeReCaptchaException::class)
        override fun execute(request: PipeRequest): PipeResponse {
            val res = httpClient.newCall(buildReq(request)).execute()
            if (res.code == 429) {
                res.close()
                throw PipeReCaptchaException("reCaptcha Challenge requested", request.url())
            }
            return res.toPipeResponse()
        }

        @Throws(IOException::class, PipeReCaptchaException::class)
        override fun executeAsync(
            request: PipeRequest,
            callback: AsyncCallback?,
        ): CancellableCall {
            val call = httpClient.newCall(buildReq(request))
            val cancellable = CancellableCall(call)
            call.enqueue(object : okhttp3.Callback {
                override fun onFailure(call: okhttp3.Call, e: IOException) {
                    cancellable.setFinished()
                    callback?.onError(e)
                }

                override fun onResponse(call: okhttp3.Call, response: okhttp3.Response) {
                    try {
                        if (response.code == 429) {
                            response.close()
                            callback?.onError(
                                PipeReCaptchaException("reCaptcha Challenge requested", request.url()),
                            )
                            return
                        }
                        callback?.onSuccess(response.toPipeResponse())
                    } catch (e: Exception) {
                        callback?.onError(e)
                    } finally {
                        cancellable.setFinished()
                    }
                }
            })
            return cancellable
        }

        private fun okhttp3.Response.toPipeResponse(): PipeResponse {
            val rawBytes = body?.bytes() ?: ByteArray(0)
            return PipeResponse(
                code,
                message,
                headers.toMultimap(),
                rawBytes.toString(Charsets.UTF_8),
                rawBytes,
                request.url.toString(),
            )
        }

        private fun buildReq(request: PipeRequest): okhttp3.Request {
            val builder = okhttp3.Request.Builder()
                .method(request.httpMethod(), request.dataToSend()?.toRequestBody())
                .url(request.url())
                .addHeader("User-Agent", WEB_USER_AGENT)

            request.headers().forEach { (name, values) ->
                if (values.size > 1) {
                    builder.removeHeader(name)
                    values.forEach { builder.addHeader(name, it) }
                } else if (values.size == 1) {
                    builder.header(name, values.first())
                }
            }
            return builder.build()
        }
    }

    private class BraveOkHttpDownloader(
        private val httpClient: OkHttpClient,
    ) : BraveDownloader() {
        @Throws(IOException::class, BraveReCaptchaException::class)
        override fun execute(request: BraveRequest): BraveResponse {
            val builder = okhttp3.Request.Builder()
                .method(request.httpMethod(), request.dataToSend()?.toRequestBody())
                .url(request.url())
                .addHeader("User-Agent", WEB_USER_AGENT)

            request.headers().forEach { (name, values) ->
                if (values.size > 1) {
                    builder.removeHeader(name)
                    values.forEach { builder.addHeader(name, it) }
                } else if (values.size == 1) {
                    builder.header(name, values.first())
                }
            }

            val res = httpClient.newCall(builder.build()).execute()
            if (res.code == 429) {
                res.close()
                throw BraveReCaptchaException("reCaptcha Challenge requested", request.url())
            }
            val bodyStr = res.body?.string()
            return BraveResponse(
                res.code,
                res.message,
                res.headers.toMultimap(),
                bodyStr,
                res.request.url.toString(),
            )
        }
    }
}
