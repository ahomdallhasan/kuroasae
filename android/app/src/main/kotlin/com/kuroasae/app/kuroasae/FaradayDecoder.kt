package com.kuroasae.app.kuroasae

import com.dokar.quickjs.QuickJs
import dev.maxrave.pipepipe.extractor.exceptions.ParsingException
import dev.maxrave.pipepipe.extractor.services.youtube.YoutubeApiDecoder
import dev.maxrave.pipepipe.extractor.services.youtube.YoutubeJavaScriptDecoder
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/**
 * On-device QuickJS cipher & n-parameter solver modeled on SimpMusic's
 * FaradayCipherEngine + ZemerCipherSolver.
 */
class FaradayDecoder(
    private val httpClient: OkHttpClient,
) : YoutubeJavaScriptDecoder {
    private data class PlayerEntry(
        val sigExpr: String,
        val nExpr: String,
        val sts: Int,
    )

    private val lock = ReentrantLock()
    private val jsDispatcher = Executors
        .newSingleThreadExecutor { runnable ->
            Thread(null, runnable, "QuickJsCipher", 32L * 1024L * 1024L)
        }
        .asCoroutineDispatcher()

    @Volatile
    private var cachedConfigs: Map<String, PlayerEntry> = emptyMap()

    @Volatile
    private var configsLoadedAtMs: Long = 0L

    @Volatile
    private var cachedPlayerId: String? = null

    @Volatile
    private var playerIdLoadedAtMs: Long = 0L

    @Volatile
    private var solverPlayerId: String? = null

    @Volatile
    private var quickJs: QuickJs? = null

    fun invalidate() {
        lock.withLock {
            cachedPlayerId = null
            playerIdLoadedAtMs = 0L
            solverPlayerId = null
            runCatching {
                runBlocking(jsDispatcher) {
                    quickJs?.close()
                    quickJs = null
                }
            }
        }
    }

    override fun getPlayerData(videoId: String): YoutubeJavaScriptDecoder.PlayerData {
        return lock.withLock {
            val playerId = resolveCurrentPlayerId()
                ?: throw ParsingException("Faraday: unable to resolve playerId")
            val configs = ensureConfigs()
            val entry = configs[playerId]
                ?: throw ParsingException("Faraday: missing config for player $playerId")
            YoutubeJavaScriptDecoder.PlayerData(playerId, entry.sts)
        }
    }

    override fun decodeBatch(
        playerId: String,
        signatures: List<String>?,
        throttlingParameters: List<String>?,
    ): YoutubeApiDecoder.BatchDecodeResult {
        val wantedSig = signatures.orEmpty().distinct()
        val wantedN = throttlingParameters.orEmpty().distinct()

        return lock.withLock {
            ensureSolverFor(playerId)
            val rt = quickJs ?: throw ParsingException("Faraday: QuickJS not ready")

            val sigMap = mutableMapOf<String, String>()
            val nMap = mutableMapOf<String, String>()

            runBlocking(jsDispatcher) {
                for (sig in wantedSig) {
                    val out = callJsFunc(rt, "_cipherSigFunc", sig)
                    if (!out.isNullOrBlank()) {
                        sigMap[sig] = out
                    }
                }
                for (n in wantedN) {
                    val out = callJsFunc(rt, "_nTransformFunc", n)
                    if (!out.isNullOrBlank() && out != n) {
                        nMap[n] = out
                    }
                }
            }

            val missing = wantedSig.count { it !in sigMap } + wantedN.count { it !in nMap }
            if (missing > 0) {
                throw ParsingException("Faraday: $missing challenges unsolved")
            }
            YoutubeApiDecoder.BatchDecodeResult(sigMap, nMap)
        }
    }

    private fun ensureSolverFor(playerId: String) {
        if (solverPlayerId == playerId && quickJs != null) return

        val entry = ensureConfigs()[playerId]
            ?: throw ParsingException("Faraday: no entry for $playerId")
        val scriptUrl =
            "https://www.youtube.com/s/player/$playerId/player_ias.vflset/en_GB/base.js"
        val playerCode = httpGetString(scriptUrl)
            ?: throw ParsingException("Faraday: failed to download player $playerId")

        val sigExpr = entry.sigExpr.replace("INPUT", "sig")
        val nExpr = entry.nExpr.replace("INPUT", "n")
        val exports =
            "; window._cipherSigFunc=function(sig){try{return $sigExpr;}catch(e){return null;}};" +
                "window._nTransformFunc=function(n){try{return $nExpr;}catch(e){return n;}}; "

        val trailer = "})(_yt_player);"
        val modified = if (trailer in playerCode) {
            playerCode.replace(trailer, "$exports $trailer")
        } else {
            "$playerCode\n$exports"
        }

        runBlocking(jsDispatcher) {
            quickJs?.close()
            quickJs = null

            val rt = QuickJs.create(jsDispatcher).apply {
                evaluationTimeoutMillis = 10_000L
                memoryLimit = 192L * 1024L * 1024L
                maxStackSize = 8L * 1024L * 1024L
            }
            try {
                rt.evaluate<Any?>("$YOUTUBE_JS_GLOBALS\n;undefined;")
                rt.evaluate<Any?>("globalThis._yt_player = globalThis._yt_player || {};\n;undefined;")
                rt.evaluate<Any?>("$modified\n;undefined;")

                val probe = callJsFunc(rt, "_nTransformFunc", "KdrqFlzJXl9EcCwlmEy")
                if (probe.isNullOrBlank() || probe == "KdrqFlzJXl9EcCwlmEy") {
                    rt.close()
                    throw ParsingException("Faraday: n-transform probe failed")
                }
                quickJs = rt
                solverPlayerId = playerId
            } catch (e: Throwable) {
                rt.close()
                throw e
            }
        }
    }

    private suspend fun callJsFunc(
        rt: QuickJs,
        fn: String,
        input: String,
    ): String? {
        val quoted = JSONObject.quote(input)
        return rt.evaluate<String?>(
            """
            (function() {
              const v = $fn($quoted);
              if (v == null) return null;
              return String(v);
            })()
            """.trimIndent(),
        )
    }

    private fun resolveCurrentPlayerId(): String? {
        val now = System.currentTimeMillis()
        val cached = cachedPlayerId
        if (cached != null && now - playerIdLoadedAtMs < 30 * 60 * 1000L) {
            return cached
        }
        val body = httpGetString("https://www.youtube.com/iframe_api") ?: return cached
        val match = Regex("""player\\?/([a-z0-9]{8})\\?/""").find(body)
        val id = match?.groupValues?.getOrNull(1) ?: return cached
        cachedPlayerId = id
        playerIdLoadedAtMs = now
        return id
    }

    private fun ensureConfigs(): Map<String, PlayerEntry> {
        val now = System.currentTimeMillis()
        if (cachedConfigs.isNotEmpty() && now - configsLoadedAtMs < 6 * 60 * 60 * 1000L) {
            return cachedConfigs
        }
        for (url in CONFIG_URLS) {
            val text = httpGetString(url) ?: continue
            val parsed = parseConfigJson(text)
            if (parsed.isNotEmpty()) {
                cachedConfigs = parsed
                configsLoadedAtMs = now
                return parsed
            }
        }
        return cachedConfigs
    }

    private fun parseConfigJson(jsonText: String): Map<String, PlayerEntry> {
        return runCatching {
            val root = JSONObject(jsonText)
            val players = root.optJSONObject("players") ?: return emptyMap()
            val map = mutableMapOf<String, PlayerEntry>()
            val keys = players.keys()
            while (keys.hasNext()) {
                val hash = keys.next()
                val obj = players.optJSONObject(hash) ?: continue
                val sig = obj.optString("sig", "")
                val nClass = obj.optString("nClass", "")
                val sts = obj.optInt("sts", 0)
                if (sig.isEmpty() || nClass.isEmpty() || sts <= 0) continue
                val nExpr =
                    "(function(n){try{var u=new g.$nClass('https://x.googlevideo.com/videoplayback?n='+n,true);" +
                        "var t=u.get('n');return(t&&t!==n)?t:n;}catch(e){return n;}})(INPUT)"
                val entry = PlayerEntry(sigExpr = sig, nExpr = nExpr, sts = sts)
                map[hash] = entry
                val aliases = obj.optJSONArray("aliases")
                if (aliases != null) {
                    for (i in 0 until aliases.length()) {
                        val a = aliases.optString(i, "")
                        if (a.isNotEmpty()) map[a] = entry
                    }
                }
            }
            map
        }.getOrDefault(emptyMap())
    }

    private fun httpGetString(url: String): String? {
        return runCatching {
            val req = Request.Builder()
                .url(url)
                .header("User-Agent", "okhttp/5.4.0")
                .build()
            httpClient.newCall(req).execute().use { res ->
                if (!res.isSuccessful) null else res.body?.string()
            }
        }.getOrNull()
    }

    companion object {
        private val CONFIG_URLS = listOf(
            "https://raw.githubusercontent.com/maxrave-dev/simpmusic-files/main/registry/player_configs.json",
            "https://raw.githubusercontent.com/MetrolistGroup/faraday/master/registry/player_configs.json",
        )

        private val YOUTUBE_JS_GLOBALS = """
            if (typeof globalThis.XMLHttpRequest === "undefined") {
                globalThis.XMLHttpRequest = { prototype: {} };
            }
            if (typeof URL === "undefined") {
                globalThis.location = {
                    hash: "", host: "www.youtube.com", hostname: "www.youtube.com",
                    href: "https://www.youtube.com/watch?v=yt-dlp-wins",
                    origin: "https://www.youtube.com", password: "", pathname: "/watch",
                    port: "", protocol: "https:", search: "?v=yt-dlp-wins", username: ""
                };
            } else {
                globalThis.location = new URL("https://www.youtube.com/watch?v=yt-dlp-wins");
            }
            if (typeof globalThis.document === "undefined") globalThis.document = Object.create(null);
            if (typeof globalThis.navigator === "undefined") globalThis.navigator = Object.create(null);
            if (typeof globalThis.self === "undefined") globalThis.self = globalThis;
            if (typeof globalThis.window === "undefined") globalThis.window = globalThis;
            if (typeof globalThis.Intl === "undefined") {
                const NumberFormat = function(l, o) { this.options = o || {}; };
                NumberFormat.supportedLocalesOf = function(l) { return Array.isArray(l) ? l : [l]; };
                NumberFormat.prototype.format = function(v) { return String(v); };
                const DateTimeFormat = function() {};
                DateTimeFormat.prototype.resolvedOptions = function() { return { timeZone: "UTC" }; };
                DateTimeFormat.prototype.format = function(v) { return String(v); };
                globalThis.Intl = { NumberFormat, DateTimeFormat };
            }
        """.trimIndent()
    }
}
