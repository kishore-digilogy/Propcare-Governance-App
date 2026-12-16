package com.casagrandepropcare.governance

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Foreground location service.
 *
 * It owns the native 20-second stationary rule so stops are detected even when
 * the Flutter isolate is suspended. Records are appended to [TrackingQueue]
 * first and broadcast second, so losing the UI never loses a fix.
 */
class TrackingService : Service(), LocationListener {
    companion object {
        const val ACTION_START = "com.example.propcare_track.START_TRACKING"
        const val ACTION_STOP = "com.example.propcare_track.STOP_TRACKING"
        const val ACTION_EVENT = "com.example.propcare_track.TRACKING_EVENT"
        const val EXTRA_EVENT = "event"

        const val PREFS = "propcare_tracking"
        const val KEY_TRACKING = "tracking"
        const val KEY_SESSION_ID = "sessionId"
        const val KEY_EMPLOYEE_ID = "employeeId"
        const val KEY_PLATFORM = "platform"
        const val KEY_INTERVAL = "intervalMs"
        const val KEY_DISTANCE_FILTER = "distanceFilterMeters"
        const val KEY_STATIONARY_RADIUS = "stationaryRadiusMeters"
        const val KEY_STATIONARY_SECONDS = "stationarySeconds"
        const val KEY_STARTED_AT = "startedAt"
        const val KEY_LAST_FIX_AT = "lastFixAt"
        const val KEY_PROVIDER = "provider"
        const val KEY_STATE = "stationaryState"
        const val KEY_ACTIVITY_ID = "activityId"
        const val KEY_SITE_ID = "siteId"
        const val KEY_BASE_URL = "baseUrl"
        const val KEY_SESSION_COOKIE = "sessionCookie"
        const val KEY_CSRF_TOKEN = "csrfToken"
        const val KEY_AUTH_TOKEN = "authToken"
        const val KEY_ORIGIN = "origin"
        const val KEY_LAST_PING_AT = "lastPingAt"
        const val KEY_APP_IN_FOREGROUND = "isAppInForeground"
        const val KEY_PENDING_PINGS = "pendingBackgroundPings"
        const val KEY_LAST_BUFFERED_PING_AT = "lastBufferedPingAt"
        const val KEY_LAST_PING_LAT = "lastPingLat"
        const val KEY_LAST_PING_LNG = "lastPingLng"
        const val KEY_LAST_PING_STATUS_CODE = "lastPingStatusCode"
        const val KEY_LAST_PING_SUCCEEDED = "lastPingSucceeded"
        const val KEY_LAST_PING_RESPONSE = "lastPingResponse"

        fun setAppInForeground(context: Context, inForeground: Boolean) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(KEY_APP_IN_FOREGROUND, inForeground)
                .apply()
        }

        fun isAppInForeground(context: Context): Boolean =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getBoolean(KEY_APP_IN_FOREGROUND, false)

        private const val CHANNEL_ID = "propcare_tracking"
        private const val NOTIFICATION_ID = 4711
        private const val MAX_ACCURACY = 50.0
        private const val BREAK_HYSTERESIS = 1.6
        private const val MAX_OFFLINE_PING_QUEUE = 2000
        private val PING_QUEUE_LOCK = Any()

        fun getPendingBackgroundPings(context: Context): List<Map<String, Any?>> {
            synchronized(PING_QUEUE_LOCK) {
                val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_PENDING_PINGS, "[]") ?: "[]"
                val arr = try {
                    JSONArray(raw)
                } catch (_: Exception) {
                    return emptyList()
                }
                val list = mutableListOf<Map<String, Any?>>()
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    list.add(TrackingQueue.toMap(obj))
                }
                return list
            }
        }

        fun ackPendingBackgroundPings(context: Context, ids: Set<String>) {
            if (ids.isEmpty()) return
            synchronized(PING_QUEUE_LOCK) {
                val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_PENDING_PINGS, "[]") ?: "[]"
                val arr = try {
                    JSONArray(raw)
                } catch (_: Exception) {
                    return
                }
                val remaining = JSONArray()
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val id = obj.optString("id", "")
                    if (id.isEmpty() || !ids.contains(id)) {
                        remaining.put(obj)
                    }
                }
                prefs.edit().putString(KEY_PENDING_PINGS, remaining.toString()).apply()
            }
        }

        fun parseIsoUtcMs(iso: String?): Long? {
            if (iso.isNullOrBlank()) return null
            val patterns = listOf(
                "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
                "yyyy-MM-dd'T'HH:mm:ss'Z'",
                "yyyy-MM-dd'T'HH:mm:ss.SSSX",
                "yyyy-MM-dd'T'HH:mm:ssX",
            )
            for (p in patterns) {
                try {
                    val fmt = java.text.SimpleDateFormat(p, java.util.Locale.US).apply {
                        timeZone = java.util.TimeZone.getTimeZone("UTC")
                    }
                    val dt = fmt.parse(iso)
                    if (dt != null) return dt.time
                } catch (_: Exception) {
                }
            }
            return null
        }

        fun clearPendingBackgroundPings(
            context: Context,
            cutoffMs: Long? = null,
            activeSessionId: String? = null,
        ) {
            synchronized(PING_QUEUE_LOCK) {
                val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                if (cutoffMs == null && activeSessionId.isNullOrEmpty()) {
                    prefs.edit().putString(KEY_PENDING_PINGS, "[]").apply()
                    return
                }
                val raw = prefs.getString(KEY_PENDING_PINGS, "[]") ?: "[]"
                val arr = try {
                    JSONArray(raw)
                } catch (_: Exception) {
                    return
                }
                val remaining = JSONArray()
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val itemSession = obj.optString("sessionId", "")
                    if (!activeSessionId.isNullOrEmpty() &&
                        itemSession.isNotEmpty() &&
                        itemSession != activeSessionId
                    ) {
                        continue
                    }
                    if (cutoffMs != null) {
                        val capStr = obj.optJSONObject("geo")?.optString("capturedAt", "")
                        val capMs = parseIsoUtcMs(capStr)
                        if (capMs != null && capMs <= cutoffMs) {
                            continue
                        }
                    }
                    remaining.put(obj)
                }
                prefs.edit().putString(KEY_PENDING_PINGS, remaining.toString()).apply()
            }
        }

        fun isTracking(context: Context): Boolean =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_TRACKING, false)

        fun batteryLevel(context: Context): Int {
            try {
                val manager = context.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
                val capacity = manager?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
                if (capacity in 1..100) return capacity
            } catch (_: Exception) {
                // Fall through to the sticky broadcast.
            }
            return try {
                val intent = context.registerReceiver(null, android.content.IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                val level = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
                val scale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
                if (level >= 0 && scale > 0) level * 100 / scale else 0
            } catch (_: Exception) {
                0
            }
        }
    }

    private lateinit var prefs: SharedPreferences
    private lateinit var locationManager: LocationManager

    private var sessionId = ""
    private var employeeId = ""
    private var platform = "android"
    private var intervalMs = 12_000L
    private var distanceFilter = 50f
    private var stationaryRadius = 30.0
    private var stationarySeconds = 120L

    private var anchorLat = Double.NaN
    private var anchorLng = Double.NaN
    private var anchorSince = 0L
    private var lastInsideAt = 0L

    private var activeId: String? = null
    private var activeStartAt = 0L
    private var activeLat = 0.0
    private var activeLng = 0.0
    private var activeAccuracy = 0.0

    private var lastEmittedAt = 0L
    private var lastEmittedLat = 0.0
    private var lastEmittedLng = 0.0
    private var updatesRegistered = false

    private val mainHandler = Handler(Looper.getMainLooper())
    private var lastLocationForPing: Location? = null
    private var connectivityManager: ConnectivityManager? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private val pingIntervalMs = 270 * 1000L // Recommended 270s (~4.5m) batch flush interval
    private val sampleIntervalMs = 15 * 1000L // Periodic ~15s sampling (including stationary)
    private val batchPointGapMs = 10 * 1000L // ~10s min gap between buffered batch items
    private val maxBatchItems = 30
    private val moveThresholdMeters = 50.0
    private val maxEnqueueAccuracyMeters = 50.0
    private var lastCapturedLat = Double.NaN
    private var lastCapturedLng = Double.NaN
    private var lastBufferedLat = Double.NaN
    private var lastBufferedLng = Double.NaN
    private var capturedStationaryForCurrentLocation = false

    private val backgroundSampleRunnable = object : Runnable {
        override fun run() {
            if (!isAppInForeground(this@TrackingService) &&
                prefs.getBoolean(KEY_TRACKING, false)
            ) {
                val loc = lastLocationForPing ?: try {
                    locationManager.getLastKnownLocation(LocationManager.GPS_PROVIDER)
                        ?: locationManager.getLastKnownLocation(LocationManager.NETWORK_PROVIDER)
                } catch (_: Exception) {
                    null
                }
                enqueueBackgroundPingItem(loc)
            }
            if (updatesRegistered) {
                mainHandler.postDelayed(this, sampleIntervalMs)
            }
        }
    }

    private val locationPingRunnable = object : Runnable {
        override fun run() {
            triggerBackgroundPing()
            if (updatesRegistered) {
                mainHandler.postDelayed(this, pingIntervalMs)
            }
        }
    }

    private fun isoUtcNow(timeMs: Long = System.currentTimeMillis()): String {
        val isoFormat = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", java.util.Locale.US).apply {
            timeZone = java.util.TimeZone.getTimeZone("UTC")
        }
        return isoFormat.format(java.util.Date(timeMs))
    }

    private fun isGpsAndPermissionActive(): Pair<Boolean, String> {
        val hasFine = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        if (!hasFine && !hasCoarse) {
            return Pair(false, "denied")
        }
        val gpsOn = try {
            locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        } catch (_: Exception) {
            false
        }
        return if (gpsOn) Pair(true, "granted") else Pair(false, "gps_off")
    }

    private fun isMockLocation(location: Location): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                location.isMock
            } else {
                @Suppress("DEPRECATION")
                location.isFromMockProvider
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun isValidCoords(lat: Double, lng: Double): Boolean =
        !lat.isNaN() && !lng.isNaN() && (abs(lat) > 0.0001 || abs(lng) > 0.0001)

    private fun persistLastKnownLatLng(lat: Double, lng: Double) {
        if (!isValidCoords(lat, lng)) return
        prefs.edit()
            .putLong(KEY_LAST_PING_LAT, java.lang.Double.doubleToRawLongBits(lat))
            .putLong(KEY_LAST_PING_LNG, java.lang.Double.doubleToRawLongBits(lng))
            .apply()
    }

    private fun resolveLastKnownLatLng(candidate: Location?): Pair<Double, Double>? {
        if (candidate != null && isValidCoords(candidate.latitude, candidate.longitude)) {
            return Pair(candidate.latitude, candidate.longitude)
        }
        val lastPingLoc = lastLocationForPing
        if (lastPingLoc != null && isValidCoords(lastPingLoc.latitude, lastPingLoc.longitude)) {
            return Pair(lastPingLoc.latitude, lastPingLoc.longitude)
        }
        if (isValidCoords(lastCapturedLat, lastCapturedLng)) {
            return Pair(lastCapturedLat, lastCapturedLng)
        }
        if (prefs.contains(KEY_LAST_PING_LAT) && prefs.contains(KEY_LAST_PING_LNG)) {
            val lat = java.lang.Double.longBitsToDouble(prefs.getLong(KEY_LAST_PING_LAT, 0L))
            val lng = java.lang.Double.longBitsToDouble(prefs.getLong(KEY_LAST_PING_LNG, 0L))
            if (isValidCoords(lat, lng)) return Pair(lat, lng)
        }
        return null
    }

    private fun enqueueBackgroundPingItem(location: Location?) {
        val now = System.currentTimeMillis()
        val lastBufferedAt = prefs.getLong(KEY_LAST_BUFFERED_PING_AT, 0L)
        val movedMeaningfully = location != null &&
            !lastBufferedLat.isNaN() &&
            !lastBufferedLng.isNaN() &&
            distanceBetween(lastBufferedLat, lastBufferedLng, location.latitude, location.longitude) >= moveThresholdMeters
        if (lastBufferedAt > 0 && (now - lastBufferedAt) < batchPointGapMs && !movedMeaningfully) {
            return
        }
        // Drop poor GPS fixes before buffering (check-in/out use separate attendance APIs).
        if (location != null && location.accuracy > maxEnqueueAccuracyMeters) {
            return
        }
        if (location != null && isValidCoords(location.latitude, location.longitude)) {
            lastBufferedLat = location.latitude
            lastBufferedLng = location.longitude
        }

        val (gpsOn, permLabel) = isGpsAndPermissionActive()
        val effectiveGpsOn = gpsOn && location != null
        val battery = batteryLevel(this)

        val geoObj = JSONObject().apply {
            if (effectiveGpsOn && location != null) {
                persistLastKnownLatLng(location.latitude, location.longitude)
                put("latitude", location.latitude)
                put("longitude", location.longitude)
                put("accuracy", location.accuracy.toDouble().coerceAtLeast(1.0))
                put("mockLocation", isMockLocation(location))
                put("locationPermission", permLabel)
            } else {
                val prev = resolveLastKnownLatLng(location)
                if (prev != null) {
                    put("latitude", prev.first)
                    put("longitude", prev.second)
                }
                put("locationPermission", if (permLabel == "granted") "gps_off" else permLabel)
            }
            put("capturedAt", isoUtcNow(now))
            if (battery >= 0) put("batteryPercent", battery)
        }

        val actKey = prefs.getString(KEY_ACTIVITY_ID, "") ?: ""
        val siteKey = prefs.getString(KEY_SITE_ID, "") ?: ""
        val currentSessionKey = when {
            actKey.isNotEmpty() -> actKey
            siteKey.isNotEmpty() -> siteKey
            sessionId.isNotEmpty() -> sessionId
            else -> ""
        }

        val item = JSONObject().apply {
            put("id", UUID.randomUUID().toString())
            if (currentSessionKey.isNotEmpty()) put("sessionId", currentSessionKey)
            put("gpsEnabled", effectiveGpsOn)
            put("geo", geoObj)
        }

        synchronized(PING_QUEUE_LOCK) {
            val raw = prefs.getString(KEY_PENDING_PINGS, "[]") ?: "[]"
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                JSONArray()
            }
            arr.put(item)
            while (arr.length() > MAX_OFFLINE_PING_QUEUE) {
                arr.remove(0)
            }
            prefs.edit()
                .putString(KEY_PENDING_PINGS, arr.toString())
                .putLong(KEY_LAST_BUFFERED_PING_AT, now)
                .apply()
        }
    }

    private fun triggerBackgroundPing() {
        if (isAppInForeground(this)) {
            android.util.Log.d("TrackingService", "App in foreground; skipping native Kotlin ping (handled by Flutter).")
            return
        }
        val loc = lastLocationForPing ?: try {
            locationManager.getLastKnownLocation(LocationManager.GPS_PROVIDER)
                ?: locationManager.getLastKnownLocation(LocationManager.NETWORK_PROVIDER)
        } catch (_: Exception) {
            null
        }
        enqueueBackgroundPingItem(loc)
        flushBackgroundPingBatch(loc)
    }

    private fun flushBackgroundPingBatch(fallbackLocation: Location? = null) {
        if (isAppInForeground(this)) {
            android.util.Log.d("TrackingService", "App in foreground; skipping native Kotlin ping (handled by Flutter).")
            return
        }

        val activityId = prefs.getString(KEY_ACTIVITY_ID, "") ?: ""
        val siteId = prefs.getString(KEY_SITE_ID, "") ?: ""
        val sessionKey = prefs.getString(KEY_SESSION_ID, "") ?: ""
        val tracking = prefs.getBoolean(KEY_TRACKING, false)
        val baseUrl = prefs.getString(KEY_BASE_URL, "https://stagegovernance.digilogy.dev/api") ?: "https://stagegovernance.digilogy.dev/api"
        val sessionCookie = prefs.getString(KEY_SESSION_COOKIE, "") ?: ""
        val csrfToken = prefs.getString(KEY_CSRF_TOKEN, "") ?: ""
        val authToken = prefs.getString(KEY_AUTH_TOKEN, "") ?: ""
        val origin = prefs.getString(KEY_ORIGIN, "https://stagegovernance.digilogy.dev") ?: "https://stagegovernance.digilogy.dev"

        if (!tracking && siteId.isEmpty() && activityId.isEmpty() && sessionKey.isEmpty()) return

        val now = System.currentTimeMillis()
        val lastPing = prefs.getLong(KEY_LAST_PING_AT, 0L)
        if (lastPing > 0 && (now - lastPing) < 180_000L) {
            android.util.Log.d("TrackingService", "Skipping Kotlin batch ping: last ping was ${(now - lastPing) / 1000}s ago (< 180s limit).")
            return
        }

        val itemsToSend = JSONArray()
        val sentIds = mutableSetOf<String>()
        val dropIds = mutableSetOf<String>()
        var batchCount = 0
        var maxSentCapturedAtMs = 0L
        var firstSentId: String? = null
        synchronized(PING_QUEUE_LOCK) {
            val raw = prefs.getString(KEY_PENDING_PINGS, "[]") ?: "[]"
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                JSONArray()
            }
            val currentSessionKey = when {
                activityId.isNotEmpty() -> activityId
                siteId.isNotEmpty() -> siteId
                sessionKey.isNotEmpty() -> sessionKey
                else -> ""
            }
            var lastAcceptedMs = 0L
            var lastAcceptedGps: Boolean? = null
            var lastAcceptedLat = Double.NaN
            var lastAcceptedLng = Double.NaN
            val remaining = JSONArray()

            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optString("id", "")
                val itemSession = obj.optString("sessionId", "")
                if (currentSessionKey.isNotEmpty() &&
                    itemSession.isNotEmpty() &&
                    itemSession != currentSessionKey
                ) {
                    if (id.isNotEmpty()) dropIds.add(id)
                    continue
                }
                if (batchCount >= maxBatchItems) {
                    remaining.put(obj)
                    continue
                }
                val geo = obj.optJSONObject("geo")
                val capMs = parseIsoUtcMs(geo?.optString("capturedAt", "")) ?: 0L
                val gps = obj.optBoolean("gpsEnabled", true)
                val lat = geo?.optDouble("latitude", Double.NaN) ?: Double.NaN
                val lng = geo?.optDouble("longitude", Double.NaN) ?: Double.NaN

                if (gps && (lat.isNaN() || lng.isNaN() || (!isValidCoords(lat, lng)))) {
                    if (id.isNotEmpty()) dropIds.add(id)
                    continue
                }

                // Server requires batch to start >= ~30s by capturedAt after lastPingAt
                if (lastAcceptedGps == null &&
                    lastPing > 0 &&
                    capMs > 0 &&
                    (capMs - lastPing) < batchPointGapMs
                ) {
                    if (id.isNotEmpty()) dropIds.add(id)
                    continue
                }

                if (lastAcceptedGps != null && capMs > 0 && lastAcceptedMs > 0) {
                    val timeDiff = capMs - lastAcceptedMs
                    var movedMeters = 0f
                    if (gps && lastAcceptedGps == true && !lat.isNaN() && !lastAcceptedLat.isNaN()) {
                        val res = FloatArray(1)
                        Location.distanceBetween(lastAcceptedLat, lastAcceptedLng, lat, lng, res)
                        movedMeters = res[0]
                    }
                    if (gps == lastAcceptedGps && timeDiff < batchPointGapMs && movedMeters < moveThresholdMeters.toFloat()) {
                        if (id.isNotEmpty()) dropIds.add(id)
                        continue
                    }
                }

                remaining.put(obj)
                if (id.isNotEmpty()) {
                    if (firstSentId == null) firstSentId = id
                    sentIds.add(id)
                }
                if (capMs > maxSentCapturedAtMs) maxSentCapturedAtMs = capMs
                val cleanGeo = if (geo != null) JSONObject(geo.toString()) else JSONObject()
                if (gps) {
                    val acc = cleanGeo.optDouble("accuracy", 1.0)
                    if (acc.isNaN() || acc <= 0.0) cleanGeo.put("accuracy", 1.0)
                }
                val cleanItem = JSONObject().apply {
                    put("gpsEnabled", gps)
                    put("geo", cleanGeo)
                }
                itemsToSend.put(cleanItem)
                batchCount = itemsToSend.length()
                lastAcceptedMs = capMs
                lastAcceptedGps = gps
                lastAcceptedLat = lat
                lastAcceptedLng = lng
            }
            if (dropIds.isNotEmpty()) {
                prefs.edit().putString(KEY_PENDING_PINGS, remaining.toString()).apply()
            }
        }

        if (batchCount == 0 && fallbackLocation != null) {
            enqueueBackgroundPingItem(fallbackLocation)
            synchronized(PING_QUEUE_LOCK) {
                val raw = prefs.getString(KEY_PENDING_PINGS, "[]") ?: "[]"
                val arr = try {
                    JSONArray(raw)
                } catch (_: Exception) {
                    JSONArray()
                }
                val limit = min(arr.length(), maxBatchItems)
                for (i in 0 until limit) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val id = obj.optString("id", "")
                    if (id.isNotEmpty()) sentIds.add(id)
                    val cleanItem = JSONObject().apply {
                        put("gpsEnabled", obj.optBoolean("gpsEnabled", true))
                        obj.optJSONObject("geo")?.let { put("geo", it) }
                    }
                    itemsToSend.put(cleanItem)
                }
                batchCount = itemsToSend.length()
            }
        }
        if (batchCount == 0) return

        val appVersion = try {
            packageManager.getPackageInfo(packageName, 0).versionName ?: "1.0.0"
        } catch (_: Exception) {
            "1.0.0"
        }

        val label = when {
            sessionKey.isNotEmpty() -> sessionKey
            siteId.isNotEmpty() -> siteId
            activityId.isNotEmpty() -> activityId
            else -> "duty"
        }

        Thread {
            try {
                val cleanBase = if (baseUrl.endsWith("/")) baseUrl else "$baseUrl/"
                val normalizedBase = if (cleanBase.endsWith("api/")) cleanBase else "${cleanBase}api/"
                val urlStr = "${normalizedBase}attendance/pings"
                android.util.Log.i(
                    "TrackingService",
                    "📤 [PING REQUEST] POST $urlStr | items=$batchCount | key=$label"
                )
                val url = java.net.URL(urlStr)
                val conn = url.openConnection() as java.net.HttpURLConnection
                conn.requestMethod = "POST"
                conn.connectTimeout = 15000
                conn.readTimeout = 15000
                conn.doOutput = true
                conn.doInput = true

                conn.setRequestProperty("Content-Type", "application/json")
                conn.setRequestProperty("Accept", "application/json")
                conn.setRequestProperty("X-PropCare-Request", "1")
                conn.setRequestProperty("Origin", origin)

                if (sessionCookie.isNotEmpty()) {
                    val cookie = if (sessionCookie.startsWith("pc_session=")) sessionCookie else "pc_session=$sessionCookie"
                    conn.setRequestProperty("Cookie", cookie)
                }
                if (csrfToken.isNotEmpty()) {
                    conn.setRequestProperty("X-CSRF-Token", csrfToken)
                }
                if (authToken.isNotEmpty()) {
                    conn.setRequestProperty("Authorization", "Bearer $authToken")
                }

                val deviceObj = JSONObject().apply {
                    put("model", Build.MODEL ?: "unknown")
                    put("make", Build.MANUFACTURER ?: "unknown")
                    put("platform", "android")
                    put("osVersion", Build.VERSION.RELEASE ?: "")
                    put("appVersion", appVersion)
                }
                val payload = JSONObject().apply {
                    put("device", deviceObj)
                    put("items", itemsToSend)
                }

                val bodyBytes = payload.toString().toByteArray(Charsets.UTF_8)
                conn.outputStream.use { os ->
                    os.write(bodyBytes)
                    os.flush()
                }

                val responseCode = conn.responseCode
                val responseBody = try {
                    val stream = if (responseCode in 200..299) conn.inputStream else conn.errorStream
                    stream?.bufferedReader()?.use { it.readText() } ?: ""
                } catch (_: Exception) {
                    ""
                }
                val succeeded = (responseCode == 200 || responseCode == 201)
                prefs.edit()
                    .putInt(KEY_LAST_PING_STATUS_CODE, responseCode)
                    .putBoolean(KEY_LAST_PING_SUCCEEDED, succeeded)
                    .putString(KEY_LAST_PING_RESPONSE, responseBody)
                    .apply()

                val parsedJson = try {
                    if (responseBody.isNotBlank()) JSONObject(responseBody) else null
                } catch (_: Exception) {
                    null
                }
                val serverLastPingAtMs = parsedJson?.let { json ->
                    parseIsoUtcMs(
                        json.optString("lastPingAt", "").ifEmpty {
                            json.optJSONObject("tracking")?.optString("lastPingAt", "") ?: ""
                        }
                    )
                }

                if (succeeded) {
                    val savedCount = if (parsedJson != null && parsedJson.has("count")) {
                        parsedJson.optInt("count", -1)
                    } else -1
                    val cutoffMs = serverLastPingAtMs ?: maxSentCapturedAtMs

                    synchronized(PING_QUEUE_LOCK) {
                        val raw = prefs.getString(KEY_PENDING_PINGS, "[]") ?: "[]"
                        val arr = try {
                            JSONArray(raw)
                        } catch (_: Exception) {
                            JSONArray()
                        }
                        val remaining = JSONArray()
                        for (i in 0 until arr.length()) {
                            val obj = arr.optJSONObject(i) ?: continue
                            val id = obj.optString("id", "")
                            val capMs = parseIsoUtcMs(obj.optJSONObject("geo")?.optString("capturedAt", ""))
                            val pastCutoff = cutoffMs > 0 && capMs != null && capMs <= cutoffMs
                            val isSent = sentIds.isNotEmpty() && sentIds.contains(id)
                            if (!isSent && !pastCutoff && (sentIds.isNotEmpty() || i >= batchCount)) {
                                remaining.put(obj)
                            }
                        }
                        val ed = prefs.edit().putString(KEY_PENDING_PINGS, remaining.toString())
                        // Backend rule: count == 0 means all skipped (stale) -> clear up to lastPingAt, no 180s backoff.
                        if (savedCount == 0) {
                            ed.putLong(KEY_LAST_PING_AT, 0L)
                        } else {
                            ed.putLong(KEY_LAST_PING_AT, System.currentTimeMillis())
                        }
                        ed.apply()
                    }
                    android.util.Log.i(
                        "TrackingService",
                        "📥 [PING RESPONSE] POST /api/attendance/pings | Status: $responseCode | Succeeded: true (count=$savedCount) | Items: $batchCount ($label) | Body: $responseBody"
                    )
                } else if (responseCode == 409) {
                    clearPendingBackgroundPings(this@TrackingService)
                    prefs.edit().putBoolean(KEY_TRACKING, false).apply()
                    android.util.Log.w(
                        "TrackingService",
                        "📥 [PING RESPONSE] POST /api/attendance/pings | Status: 409 | Succeeded: false (NO_OPEN_SESSION) — clearing queue & stopping service | Body: $responseBody"
                    )
                    mainHandler.post { stopSelf() }
                } else if (responseCode == 422) {
                    synchronized(PING_QUEUE_LOCK) {
                        val raw = prefs.getString(KEY_PENDING_PINGS, "[]") ?: "[]"
                        val arr = try {
                            JSONArray(raw)
                        } catch (_: Exception) {
                            JSONArray()
                        }
                        val remaining = JSONArray()
                        for (i in 0 until arr.length()) {
                            val obj = arr.optJSONObject(i) ?: continue
                            val id = obj.optString("id", "")
                            val capMs = parseIsoUtcMs(obj.optJSONObject("geo")?.optString("capturedAt", ""))
                            val pastCutoff = serverLastPingAtMs != null && capMs != null && capMs <= serverLastPingAtMs
                            if (!sentIds.contains(id) && !pastCutoff) {
                                remaining.put(obj)
                            }
                        }
                        prefs.edit().putString(KEY_PENDING_PINGS, remaining.toString()).apply()
                    }
                    android.util.Log.w(
                        "TrackingService",
                        "📥 [PING RESPONSE] POST /api/attendance/pings | Status: 422 | Succeeded: false (VALIDATION_OR_STALE) — dropped rejected batch | Body: $responseBody"
                    )
                } else if (responseCode == 429) {
                    if (serverLastPingAtMs != null) {
                        clearPendingBackgroundPings(this@TrackingService, cutoffMs = serverLastPingAtMs)
                    }
                    val lowerBody = responseBody.lowercase()
                    val isBatchTooSoon = lowerBody.contains("starts too soon") ||
                        (lowerBody.contains("too soon") && lowerBody.contains("capturedat"))
                    val headId = firstSentId
                    if (isBatchTooSoon && headId != null) {
                        ackPendingBackgroundPings(this@TrackingService, setOf(headId))
                        prefs.edit().putLong(KEY_LAST_PING_AT, 0L).apply()
                    } else {
                        prefs.edit().putLong(KEY_LAST_PING_AT, System.currentTimeMillis()).apply()
                    }
                    android.util.Log.w(
                        "TrackingService",
                        "❌ [PING RESPONSE] POST /api/attendance/pings | Status: 429 | Succeeded: false (${if (isBatchTooSoon) "BATCH_TOO_SOON_30S" else "RATE_LIMITED"}) | Items: $batchCount ($label) | Body: $responseBody"
                    )
                } else {
                    android.util.Log.w(
                        "TrackingService",
                        "📥 [PING RESPONSE] POST /api/attendance/pings | Status: $responseCode | Succeeded: false | Items: $batchCount ($label) | Body: $responseBody"
                    )
                }
                conn.disconnect()
            } catch (e: Exception) {
                prefs.edit()
                    .putInt(KEY_LAST_PING_STATUS_CODE, -1)
                    .putBoolean(KEY_LAST_PING_SUCCEEDED, false)
                    .putString(KEY_LAST_PING_RESPONSE, e.message ?: e.toString())
                    .apply()
                android.util.Log.e(
                    "TrackingService",
                    "📥 [PING RESPONSE] POST /api/attendance/pings | Status: null | Succeeded: false (EXCEPTION) | Items: $batchCount ($label) | Error: ${e.message}",
                    e
                )
            }
        }.start()
    }

    private val stationaryHeartbeatRunnable = object : Runnable {
        override fun run() {
            checkStationaryHeartbeat()
            if (updatesRegistered) {
                mainHandler.postDelayed(this, 3_000L)
            }
        }
    }

    private fun checkStationaryHeartbeat() {
        if (anchorLat.isNaN() || anchorSince <= 0) return
        val now = System.currentTimeMillis()
        if (now < anchorSince) return

        val heldMs = now - anchorSince
        if (heldMs >= stationarySeconds * 1_000) {
            if (activeId == null) {
                activeId = UUID.randomUUID().toString()
                activeStartAt = anchorSince
                activeLat = anchorLat
                activeLng = anchorLng
                activeAccuracy = if (activeAccuracy > 0) activeAccuracy else 5.0
                emitStationary("stationary_started", now, null, 0, "active")
            } else if (activeStartAt > 0) {
                val duration = ((now - activeStartAt) / 1_000).toInt().coerceIn(0, 86400)
                emitStationary("stationary_updated", now, now, duration, "active")
            }
            persistState()
        }
    }

    override fun onCreate() {
        super.onCreate()
        prefs = getSharedPreferences(PREFS, MODE_PRIVATE)
        locationManager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        createChannel()
        restoreState()
        registerNetworkRecoveryCallback()
    }

    @Suppress("MissingPermission")
    private fun registerNetworkRecoveryCallback() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    mainHandler.post {
                        if (!isAppInForeground(this@TrackingService) &&
                            prefs.getBoolean(KEY_TRACKING, false)
                        ) {
                            flushBackgroundPingBatch(lastLocationForPing)
                        }
                    }
                }
            }
            cm.registerDefaultNetworkCallback(cb)
            connectivityManager = cm
            networkCallback = cb
        } catch (_: Exception) {
        }
    }

    private fun unregisterNetworkRecoveryCallback() {
        try {
            val cb = networkCallback ?: return
            connectivityManager?.unregisterNetworkCallback(cb)
        } catch (_: Exception) {
        } finally {
            networkCallback = null
            connectivityManager = null
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            if (intent?.action == ACTION_STOP) {
                stopSelf()
                return START_NOT_STICKY
            }

            val starting = intent?.action == ACTION_START || intent == null
            if (starting) {
                val previousActivityId = prefs.getString(KEY_ACTIVITY_ID, "") ?: ""
                readConfig(intent)
                val newActivityId = prefs.getString(KEY_ACTIVITY_ID, "") ?: ""
                if (intent?.action == ACTION_START &&
                    newActivityId.isNotEmpty() &&
                    previousActivityId.isNotEmpty() &&
                    newActivityId != previousActivityId
                ) {
                    clearPendingBackgroundPings(this, activeSessionId = newActivityId)
                    prefs.edit()
                        .putLong(KEY_LAST_PING_AT, 0L)
                        .putLong(KEY_LAST_BUFFERED_PING_AT, 0L)
                        .apply()
                }
                prefs.edit()
                    .putBoolean(KEY_TRACKING, true)
                    .putString(KEY_SESSION_ID, sessionId)
                    .putString(KEY_EMPLOYEE_ID, employeeId)
                    .apply()
                // Must call startForeground after startForegroundService or Android
                // kills the whole process (common on real devices / Android 12–14).
                val foregroundOk = startForegroundCompat()
                if (!foregroundOk) {
                    return START_NOT_STICKY
                }
                if (!hasLocationPermission()) {
                    // Promoted to FGS safely, but cannot track — stop cleanly.
                    prefs.edit().putBoolean(KEY_TRACKING, false).apply()
                    stopSelf()
                    return START_NOT_STICKY
                }
                startUpdates()
                broadcast(
                    JSONObject()
                        .put("type", "status")
                        .put("tracking", true)
                        .put("sessionId", sessionId),
                )
            }
            return START_STICKY
        } catch (error: Exception) {
            android.util.Log.e("TrackingService", "onStartCommand failed: ${error.message}", error)
            // Satisfy FGS contract if we were started via startForegroundService.
            startForegroundCompat()
            prefs.edit().putBoolean(KEY_TRACKING, false).apply()
            stopSelf()
            return START_NOT_STICKY
        }
    }

    private fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    override fun onDestroy() {
        unregisterNetworkRecoveryCallback()
        stopUpdates()
        prefs.edit().putBoolean(KEY_TRACKING, false).apply()
        broadcast(JSONObject().put("type", "status").put("tracking", false))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    // ── Config ───────────────────────────────────────────────────────────────

    private fun readConfig(intent: Intent?) {
        sessionId = intent?.getStringExtra(KEY_SESSION_ID)
            ?: prefs.getString(KEY_SESSION_ID, null)
            ?: ""
        employeeId = intent?.getStringExtra(KEY_EMPLOYEE_ID)
            ?: prefs.getString(KEY_EMPLOYEE_ID, null)
            ?: ""
        platform = intent?.getStringExtra(KEY_PLATFORM)
            ?: prefs.getString(KEY_PLATFORM, null)
            ?: "android"
        intervalMs = intent?.getLongExtra(KEY_INTERVAL, 0L)?.takeIf { it > 0 }
            ?: prefs.getLong(KEY_INTERVAL, 12_000L)
        distanceFilter = intent?.getFloatExtra(KEY_DISTANCE_FILTER, -1f)?.takeIf { it >= 0 }
            ?: prefs.getFloat(KEY_DISTANCE_FILTER, 5f)
        stationaryRadius = intent?.getDoubleExtra(KEY_STATIONARY_RADIUS, -1.0)?.takeIf { it > 0 }
            ?: prefs.getFloat(KEY_STATIONARY_RADIUS, 30f).toDouble()
        stationarySeconds = intent?.getLongExtra(KEY_STATIONARY_SECONDS, 0L)?.takeIf { it > 0 }
            ?: prefs.getLong(KEY_STATIONARY_SECONDS, 300L)

        val actId = intent?.getStringExtra(KEY_ACTIVITY_ID) ?: prefs.getString(KEY_ACTIVITY_ID, "") ?: ""
        val siteIdExtra = intent?.getStringExtra(KEY_SITE_ID) ?: prefs.getString(KEY_SITE_ID, "") ?: ""
        val bUrl = intent?.getStringExtra(KEY_BASE_URL) ?: prefs.getString(KEY_BASE_URL, "") ?: ""
        val sCookie = intent?.getStringExtra(KEY_SESSION_COOKIE) ?: prefs.getString(KEY_SESSION_COOKIE, "") ?: ""
        val csrf = intent?.getStringExtra(KEY_CSRF_TOKEN) ?: prefs.getString(KEY_CSRF_TOKEN, "") ?: ""
        val token = intent?.getStringExtra(KEY_AUTH_TOKEN) ?: prefs.getString(KEY_AUTH_TOKEN, "") ?: ""
        val orig = intent?.getStringExtra(KEY_ORIGIN) ?: prefs.getString(KEY_ORIGIN, "") ?: ""

        val editor = prefs.edit()
            .putString(KEY_SESSION_ID, sessionId)
            .putString(KEY_EMPLOYEE_ID, employeeId)
            .putString(KEY_PLATFORM, platform)
            .putLong(KEY_INTERVAL, intervalMs)
            .putFloat(KEY_DISTANCE_FILTER, distanceFilter)
            .putFloat(KEY_STATIONARY_RADIUS, stationaryRadius.toFloat())
            .putLong(KEY_STATIONARY_SECONDS, stationarySeconds)
            .putLong(KEY_STARTED_AT, prefs.getLong(KEY_STARTED_AT, System.currentTimeMillis()))

        if (actId.isNotEmpty()) editor.putString(KEY_ACTIVITY_ID, actId)
        if (siteIdExtra.isNotEmpty()) editor.putString(KEY_SITE_ID, siteIdExtra)
        if (bUrl.isNotEmpty()) editor.putString(KEY_BASE_URL, bUrl)
        if (sCookie.isNotEmpty()) editor.putString(KEY_SESSION_COOKIE, sCookie)
        if (csrf.isNotEmpty()) editor.putString(KEY_CSRF_TOKEN, csrf)
        if (token.isNotEmpty()) editor.putString(KEY_AUTH_TOKEN, token)
        if (orig.isNotEmpty()) editor.putString(KEY_ORIGIN, orig)
        editor.apply()
    }

    // ── Location updates ─────────────────────────────────────────────────────

    private fun startUpdates() {
        if (updatesRegistered) return
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            broadcast(
                JSONObject()
                    .put("type", "error")
                    .put("message", "Location permission is missing, so background tracking cannot run.")
            )
            return
        }
        try {
            locationManager.requestLocationUpdates(
                LocationManager.GPS_PROVIDER,
                intervalMs,
                distanceFilter,
                this,
                Looper.getMainLooper(),
            )
            if (locationManager.allProviders.contains(LocationManager.NETWORK_PROVIDER)) {
                locationManager.requestLocationUpdates(
                    LocationManager.NETWORK_PROVIDER,
                    intervalMs * 2,
                    distanceFilter * 2,
                    this,
                    Looper.getMainLooper(),
                )
            }
            updatesRegistered = true
            lastCapturedLat = Double.NaN
            lastCapturedLng = Double.NaN
            capturedStationaryForCurrentLocation = false
            mainHandler.removeCallbacks(stationaryHeartbeatRunnable)
            mainHandler.postDelayed(stationaryHeartbeatRunnable, 3_000L)
            mainHandler.removeCallbacks(backgroundSampleRunnable)
            mainHandler.postDelayed(backgroundSampleRunnable, sampleIntervalMs)
            mainHandler.removeCallbacks(locationPingRunnable)
            mainHandler.postDelayed(locationPingRunnable, pingIntervalMs)

            // Seed with the last known fix so the map is not empty on resume.
            val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
            var best: Location? = null
            for (provider in providers) {
                val candidate = try {
                    locationManager.getLastKnownLocation(provider)
                } catch (_: Exception) {
                    null
                }
                if (candidate != null && (best == null || candidate.time > best.time)) best = candidate
            }
            best?.let { handleLocation(it) }
        } catch (error: SecurityException) {
            broadcast(
                JSONObject()
                    .put("type", "error")
                    .put("message", "Background location permission was revoked.")
            )
        } catch (error: Exception) {
            broadcast(
                JSONObject()
                    .put("type", "error")
                    .put("message", error.message ?: "Unable to start location updates.")
            )
        }
    }

    private fun stopUpdates() {
        mainHandler.removeCallbacks(stationaryHeartbeatRunnable)
        mainHandler.removeCallbacks(backgroundSampleRunnable)
        mainHandler.removeCallbacks(locationPingRunnable)
        lastCapturedLat = Double.NaN
        lastCapturedLng = Double.NaN
        lastBufferedLat = Double.NaN
        lastBufferedLng = Double.NaN
        capturedStationaryForCurrentLocation = false
        if (!updatesRegistered) return
        try {
            locationManager.removeUpdates(this)
        } catch (_: Exception) {
            // Nothing to remove.
        }
        val now = System.currentTimeMillis()
        if (activeId != null) {
            val end = if (lastInsideAt > 0) lastInsideAt else now
            val duration = ((end - activeStartAt) / 1_000).toInt().coerceAtLeast(0)
            emitStationary("stationary_completed", now, end, duration, "completed")
            activeId = null
        } else if (!anchorLat.isNaN() && anchorSince > 0) {
            val heldMs = now - anchorSince
            if (heldMs >= stationarySeconds * 1_000) {
                activeId = UUID.randomUUID().toString()
                activeStartAt = anchorSince
                activeLat = anchorLat
                activeLng = anchorLng
                activeAccuracy = if (activeAccuracy > 0) activeAccuracy else 5.0
                val duration = (heldMs / 1_000).toInt().coerceAtLeast(stationarySeconds.toInt())
                emitStationary("stationary_completed", now, now, duration, "completed")
                activeId = null
            }
        }
        persistState()
        updatesRegistered = false
    }

    override fun onLocationChanged(location: Location) = handleLocation(location)

    override fun onProviderEnabled(provider: String) {}

    override fun onProviderDisabled(provider: String) {
        broadcast(
            JSONObject()
                .put("type", "error")
                .put("message", "$provider was turned off. Tracking will continue with the remaining provider.")
        )
    }

    @Deprecated("Deprecated in Android")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

    private fun handleLocation(location: Location) {
        val now = if (location.time > 0) location.time else System.currentTimeMillis()
        val lat = location.latitude
        val lng = location.longitude

        // Two providers can report the same fix. Keep the stream clean.
        if (lastEmittedAt > 0 && abs(now - lastEmittedAt) < 1_500 &&
            distanceBetween(lastEmittedLat, lastEmittedLng, lat, lng) < 2
        ) {
            return
        }
        lastEmittedAt = now
        lastEmittedLat = lat
        lastEmittedLng = lng

        handleStationary(location, now)

        val stationary = activeId != null ||
            (location.hasSpeed() && location.speed < 0.5f)

        // Capture every fix (moved >= distanceFilter or periodic time elapsed) without stationary hold suppression
        // so the backend can accurately compute travel & halt segments from raw pings.
        val distFromLastCaptured = if (lastCapturedLat.isNaN() || lastCapturedLng.isNaN()) {
            Double.MAX_VALUE
        } else {
            distanceBetween(lastCapturedLat, lastCapturedLng, lat, lng)
        }
        val shouldCaptureToLocalDb = distFromLastCaptured >= distanceFilter ||
            (now - prefs.getLong(KEY_LAST_FIX_AT, 0L)) >= batchPointGapMs

        val record = JSONObject()
            .put("type", "location")
            .put("id", UUID.randomUUID().toString())
            .put("employeeId", employeeId)
            .put("sessionId", sessionId)
            .put("latitude", lat)
            .put("longitude", lng)
            .put("accuracy", location.accuracy.toDouble())
            .put("speed", if (location.hasSpeed()) location.speed.toDouble() else JSONObject.NULL)
            .put("bearing", if (location.hasBearing()) location.bearing.toDouble() else JSONObject.NULL)
            .put("battery", batteryLevel(this))
            .put("platform", "android")
            .put("movementStatus", if (stationary) "stationary" else "moving")
            .put("recordedAt", now)
            .put("source", "native")

        if (shouldCaptureToLocalDb) {
            lastCapturedLat = lat
            lastCapturedLng = lng
            TrackingQueue.append(this, record)
        }
        broadcast(record)
        persistLastKnownLatLng(lat, lng)
        prefs.edit().putLong(KEY_LAST_FIX_AT, now).putString(KEY_PROVIDER, location.provider).apply()

        // ── Native background batch buffer + 270s flush to API ────────────────
        lastLocationForPing = location
        if (!isAppInForeground(this)) {
            enqueueBackgroundPingItem(location)
            val lastPing = prefs.getLong(KEY_LAST_PING_AT, 0L)
            if (lastPing == 0L || (now - lastPing) >= pingIntervalMs) {
                flushBackgroundPingBatch(location)
            }
        }
    }

    // ── Stationary state machine (mirror of StationaryDetector in Dart) ──────

    private fun handleStationary(location: Location, now: Long) {
        if (location.accuracy > MAX_ACCURACY) return

        if (anchorLat.isNaN()) {
            setAnchor(location, now)
            persistState()
            return
        }
        if (now < anchorSince) return

        val distance = distanceBetween(anchorLat, anchorLng, location.latitude, location.longitude)
        val breakDistance = stationaryRadius * BREAK_HYSTERESIS

        if (distance <= breakDistance) {
            lastInsideAt = now
            if (activeId == null && now - anchorSince >= stationarySeconds * 1_000) {
                activeId = UUID.randomUUID().toString()
                activeStartAt = anchorSince
                activeLat = anchorLat
                activeLng = anchorLng
                activeAccuracy = location.accuracy.toDouble()
                emitStationary("stationary_started", now, null, 0, "active")
            } else if (activeId != null) {
                val duration = ((now - activeStartAt) / 1_000).toInt().coerceAtLeast(0)
                emitStationary("stationary_updated", now, now, duration, "active")
            }
        } else {
            val end = if (lastInsideAt > 0) lastInsideAt else now
            val heldMs = end - anchorSince
            if (activeId != null) {
                val duration = ((end - activeStartAt) / 1_000).toInt().coerceAtLeast(0)
                emitStationary("stationary_completed", now, end, duration, "completed")
                activeId = null
            } else if (heldMs >= stationarySeconds * 1_000) {
                activeId = UUID.randomUUID().toString()
                activeStartAt = anchorSince
                activeLat = anchorLat
                activeLng = anchorLng
                activeAccuracy = location.accuracy.toDouble()
                val duration = (heldMs / 1_000).toInt().coerceAtLeast(stationarySeconds.toInt())
                emitStationary("stationary_completed", now, end, duration, "completed")
                activeId = null
            }
            setAnchor(location, now)
        }
        persistState()
    }

    private fun setAnchor(location: Location, now: Long) {
        anchorLat = location.latitude
        anchorLng = location.longitude
        anchorSince = now
        lastInsideAt = now
    }

    private fun emitStationary(
        type: String,
        now: Long,
        endAt: Long?,
        duration: Int,
        status: String,
    ) {
        val id = activeId ?: return
        // Never emit a hold with uninitialized or zero coordinates.
        if (abs(activeLat) < 0.0001 && abs(activeLng) < 0.0001) return
        val event = JSONObject()
            .put("type", type)
            .put("id", id)
            .put("employeeId", employeeId)
            .put("sessionId", sessionId)
            .put("latitude", activeLat)
            .put("longitude", activeLng)
            .put("startAt", activeStartAt)
            .put("durationSeconds", duration)
            .put("accuracy", activeAccuracy)
            .put("battery", batteryLevel(this))
            .put("status", status)
            .put("radiusMeters", stationaryRadius)
            .put("recordedAt", now)
            .put("source", "native")
        if (endAt != null) event.put("endAt", endAt)

        TrackingQueue.append(this, event)
        broadcast(event)
    }

    // ── Persistence so a process restart keeps the current stop ─────────────

    private fun persistState() {
        val state = JSONObject()
            .put("anchorLat", anchorLat)
            .put("anchorLng", anchorLng)
            .put("anchorSince", anchorSince)
            .put("lastInsideAt", lastInsideAt)
            .put("activeId", activeId ?: JSONObject.NULL)
            .put("activeStartAt", activeStartAt)
            .put("activeLat", activeLat)
            .put("activeLng", activeLng)
            .put("activeAccuracy", activeAccuracy)
        prefs.edit().putString(KEY_STATE, state.toString()).apply()
    }

    private fun restoreState() {
        val raw = prefs.getString(KEY_STATE, null) ?: return
        try {
            val state = JSONObject(raw)
            anchorLat = state.optDouble("anchorLat", Double.NaN)
            anchorLng = state.optDouble("anchorLng", Double.NaN)
            anchorSince = state.optLong("anchorSince", 0L)
            lastInsideAt = state.optLong("lastInsideAt", 0L)
            activeId = state.optString("activeId", "").takeIf { it.isNotEmpty() }
            activeStartAt = state.optLong("activeStartAt", 0L)
            activeLat = state.optDouble("activeLat", Double.NaN)
            activeLng = state.optDouble("activeLng", Double.NaN)
            activeAccuracy = state.optDouble("activeAccuracy", 0.0)
            // If active coordinates are invalid, discard the active hold entirely.
            if (activeId != null && (activeLat.isNaN() || activeLng.isNaN() ||
                    (kotlin.math.abs(activeLat) < 0.0001 && kotlin.math.abs(activeLng) < 0.0001))) {
                activeId = null
                activeStartAt = 0L
                activeLat = 0.0
                activeLng = 0.0
            }
        } catch (_: Exception) {
            // Corrupt state is not worth crashing over.
        }
    }

    // ── Notification / broadcast ─────────────────────────────────────────────

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Field tracking",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Keeps PropCare Track recording your route during the work day."
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    /**
     * Always attempts to satisfy the startForegroundService contract.
     * Returning false means tracking should not continue; the notification
     * may still have been posted so Android does not kill the app process.
     */
    private fun startForegroundCompat(): Boolean {
        val notification = buildNotification()
        // Preferred path: location-typed FGS (matches manifest).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && hasLocationPermission()) {
            try {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                )
                return true
            } catch (error: Exception) {
                android.util.Log.e(
                    "TrackingService",
                    "startForeground(LOCATION) failed: ${error.message}",
                    error,
                )
            }
        }
        // Fallback: still call startForeground so the system does not kill us with
        // "Context.startForegroundService() did not then call Service.startForeground()".
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                try {
                    startForeground(
                        NOTIFICATION_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                    )
                } catch (_: SecurityException) {
                    @Suppress("DEPRECATION")
                    startForeground(NOTIFICATION_ID, notification)
                } catch (_: Exception) {
                    @Suppress("DEPRECATION")
                    startForeground(NOTIFICATION_ID, notification)
                }
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            // Fallback promotion only keeps process alive — do not continue tracking.
            false
        } catch (error: Exception) {
            android.util.Log.e(
                "TrackingService",
                "startForeground fallback failed: ${error.message}",
                error,
            )
            try {
                prefs.edit().putBoolean(KEY_TRACKING, false).apply()
            } catch (_: Exception) {
            }
            stopSelf()
            false
        }
    }

    private fun buildNotification(): Notification {
        val launch = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pending = PendingIntent.getActivity(
            this,
            0,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("PropCare Track")
            .setContentText("Field tracking is active · route being recorded")
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentIntent(pending)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build()
    }

    private fun broadcast(event: JSONObject) {
        try {
            val intent = Intent(ACTION_EVENT)
                .setPackage(packageName)
                .putExtra(EXTRA_EVENT, event.toString())
            sendBroadcast(intent)
        } catch (_: Exception) {
            // The record is already queued; the live UI will catch up on drain.
        }
    }

    private fun distanceBetween(lat1: Double, lng1: Double, lat2: Double, lng2: Double): Double {
        val earthRadius = 6_371_000.0
        val dLat = Math.toRadians(lat2 - lat1)
        val dLng = Math.toRadians(lng2 - lng1)
        val a = sin(dLat / 2) * sin(dLat / 2) +
            cos(Math.toRadians(lat1)) * cos(Math.toRadians(lat2)) * sin(dLng / 2) * sin(dLng / 2)
        return 2 * earthRadius * asin(min(1.0, sqrt(a)))
    }
}
