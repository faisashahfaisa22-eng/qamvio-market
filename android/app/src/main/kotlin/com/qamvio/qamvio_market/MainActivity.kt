package com.qamvio.qamvio_market

import android.Manifest.permission.ACCESS_COARSE_LOCATION
import android.Manifest.permission.ACCESS_FINE_LOCATION
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val gps by lazy { requireNotNull(getSystemService(LocationManager::class.java)) }
    private val handler = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private var speech: MethodChannel.Result? = null

    @Deprecated("Legacy result callback for FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 7813) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val callback = speech ?: return
        speech = null
        val matches = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
        callback.success(if (resultCode == RESULT_OK) matches?.firstOrNull() else null)
    }

    private var waitingPermission = false
    private val timeout = Runnable { finishFix("timeout") }
    private val listener = object : LocationListener {
        override fun onLocationChanged(p: Location) {
            if (pending == null) return
            val age = SystemClock.elapsedRealtimeNanos() - p.elapsedRealtimeNanos
            if (age !in 0L..15000000000L || !p.hasAccuracy() ||
                !p.accuracy.isFinite() || p.accuracy <= 0f || p.accuracy > 50f) return
            @Suppress("DEPRECATION")
            val mock = if (Build.VERSION.SDK_INT >= 31) p.isMock else p.isFromMockProvider
            if (mock) {
                finishFix("mock")
                return
            }
            finishFix(null, mapOf("lat" to p.latitude, "lng" to p.longitude,
                "accuracy" to p.accuracy.toDouble(), "ageMs" to age / 1000000))
        }
        override fun onProviderDisabled(provider: String) { finishFix("disabled") }
        override fun onProviderEnabled(provider: String) {}
        @Deprecated("Legacy listener")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "qamvio/checkout")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "voiceSearch" -> {
                        val tag = call.arguments as? String
                        if (speech != null || (tag != "ps-AF" && tag != "fa-AF")) {
                            result.error("unavailable", "Voice search unavailable", null)
                            return@setMethodCallHandler
                        }
                        speech = result
                        runCatching {
                            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, tag)
                                .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                            startActivityForResult(intent, 7813)
                        }.onFailure {
                            speech = null
                            result.error("unavailable", "Speech recognition unavailable", null)
                        }
                    }
                    "vpn" -> result.success(runCatching {
                        val cm = requireNotNull(getSystemService(ConnectivityManager::class.java))
                        cm.getNetworkCapabilities(cm.activeNetwork)
                            ?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
                    }.getOrDefault(false))
                    "settings" -> {
                        val intent = when (call.arguments as? String) {
                            "vpn" -> Intent("android.settings.VPN_SETTINGS")
                            "permission" -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName"))
                            else -> Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
                        }
                        result.success(runCatching { startActivity(intent) }
                            .recoverCatching { startActivity(Intent(Settings.ACTION_SETTINGS)) }.isSuccess)
                    }
                    "fix" -> {
                        if (pending != null) {
                            result.error("busy", "Location pending", null)
                        } else {
                            pending = result
                            if (checkSelfPermission(ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                                waitingPermission = true
                                requestPermissions(arrayOf(ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION), 7812)
                            } else locate()
                        }
                    }
                    "cancel" -> {
                        finishFix("cancelled")
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code != 7812 || !waitingPermission) return
        waitingPermission = false
        if (pending != null) locate()
    }

    private fun locate() {
        if (checkSelfPermission(ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            finishFix("permission")
            return
        }
        try {
            if (!gps.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                finishFix("disabled")
                return
            }
            handler.postDelayed(timeout, 45000L)
            gps.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 0f, listener, Looper.getMainLooper())
        } catch (_: SecurityException) {
            finishFix("permission")
        } catch (_: IllegalArgumentException) {
            finishFix("disabled")
        }
    }

    private fun finishFix(error: String?, value: Any? = null) {
        val result = pending ?: return
        pending = null
        waitingPermission = false
        handler.removeCallbacks(timeout)
        runCatching { gps.removeUpdates(listener) }
        if (error == null) result.success(value) else result.error(error, error, null)
    }

    override fun onStop() {
        if (!waitingPermission) finishFix("cancelled")
        super.onStop()
    }

    override fun onDestroy() {
        finishFix("cancelled")
        speech?.success(null)
        speech = null
        super.onDestroy()
    }
}
