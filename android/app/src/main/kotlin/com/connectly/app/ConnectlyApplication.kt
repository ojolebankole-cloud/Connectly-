package com.connectly.app

import android.app.Application
import android.os.Bundle
import com.hiennv.flutter_callkit_incoming.CallkitEventCallback
import com.hiennv.flutter_callkit_incoming.FlutterCallkitIncomingPlugin
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

class ConnectlyApplication : Application() {
    private val callkitEventCallback = object : CallkitEventCallback {
        override fun onCallEvent(
            event: CallkitEventCallback.CallEvent,
            callData: Bundle
        ) {
            when (event.name.lowercase()) {
                "accept" -> submitNativeCallAction("accept", callData)
                "decline" -> submitNativeCallAction("decline", callData)
                "end", "ended", "disconnect" -> submitNativeCallAction("end", callData)
                "timeout", "timedout" -> submitNativeCallAction("timeout", callData)
                else -> Unit
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        FlutterCallkitIncomingPlugin.registerEventCallback(callkitEventCallback)
    }

    private fun extraValue(bundle: Bundle, key: String): String? {
        bundle.getString(key)?.let { return it }
        when (val extra = bundle.get("extra")) {
            is Bundle -> extra.getString(key)?.let { return it }
            is Map<*, *> -> extra[key]?.toString()?.let { return it }
        }
        return null
    }

    private fun submitNativeCallAction(action: String, callData: Bundle) {
        val token = extraValue(callData, "callActionToken") ?: return
        val endpoint = extraValue(callData, "callActionUrl") ?: return
        val parsed = try { URL(endpoint) } catch (_: Exception) { return }
        if (parsed.host != "bgribwhwsdpidawbevcg.supabase.co" ||
            parsed.path != "/functions/v1/connectly-call-action" ||
            parsed.protocol != "https") return

        Thread {
            var connection: HttpURLConnection? = null
            try {
                connection = (parsed.openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 5000
                    readTimeout = 5000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                }
                val body = JSONObject()
                    .put("action", action)
                    .put("token", token)
                    .toString()
                    .toByteArray(Charsets.UTF_8)
                connection.outputStream.use { it.write(body) }
                connection.responseCode
            } catch (_: Exception) {
                // The Flutter-side action event is the foreground fallback;
                // the server-side call timeout/liveness job is the final safety net.
            } finally {
                connection?.disconnect()
            }
        }.start()
    }
}
