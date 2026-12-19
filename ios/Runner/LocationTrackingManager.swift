import CoreLocation
import Flutter
import Network
import UIKit

/// Core Location bridge.
///
/// Mirrors the Kotlin service: it owns the 20-second stationary state machine,
/// appends every fix to a durable queue and streams the same record to Flutter
/// while the app is alive.
final class LocationTrackingManager: NSObject, CLLocationManagerDelegate, FlutterStreamHandler {
    private enum Keys {
        static let tracking = "propcare.tracking.active"
        static let sessionId = "propcare.tracking.sessionId"
        static let employeeId = "propcare.tracking.employeeId"
        static let platform = "propcare.tracking.platform"
        static let interval = "propcare.tracking.intervalMs"
        static let distanceFilter = "propcare.tracking.distanceFilter"
        static let stationaryRadius = "propcare.tracking.stationaryRadius"
        static let stationarySeconds = "propcare.tracking.stationarySeconds"
        static let startedAt = "propcare.tracking.startedAt"
        static let lastFixAt = "propcare.tracking.lastFixAt"
        static let provider = "propcare.tracking.provider"
        static let state = "propcare.tracking.stationaryState"
        static let activityId = "propcare.tracking.activityId"
        static let siteId = "propcare.tracking.siteId"
        static let baseUrl = "propcare.tracking.baseUrl"
        static let sessionCookie = "propcare.tracking.sessionCookie"
        static let csrfToken = "propcare.tracking.csrfToken"
        static let authToken = "propcare.tracking.authToken"
        static let origin = "propcare.tracking.origin"
        static let lastPingAt = "propcare.tracking.lastPingAt"
        static let pendingPings = "propcare.tracking.pendingPings"
        static let lastBufferedPingAt = "propcare.tracking.lastBufferedPingAt"
        static let lastLat = "propcare.tracking.lastLat"
        static let lastLng = "propcare.tracking.lastLng"
        static let lastPingStatusCode = "propcare.tracking.lastPingStatusCode"
        static let lastPingSucceeded = "propcare.tracking.lastPingSucceeded"
        static let lastPingResponse = "propcare.tracking.lastPingResponse"
    }

    private let methodChannel: FlutterMethodChannel
    private let eventChannel: FlutterEventChannel
    private let manager = CLLocationManager()
    private let defaults = UserDefaults.standard

    private var sink: FlutterEventSink?

    private var sessionId = ""
    private var employeeId = ""
    private var platform = "ios"
    private var intervalMs: TimeInterval = 12
    private var distanceFilter: CLLocationDistance = 50
    private var stationaryRadius: CLLocationDistance = 30
    private var stationarySeconds: TimeInterval = 120

    private var anchor: CLLocation?
    private var anchorSince: Date?
    private var lastInsideAt: Date?
    private var activeId: String?
    private var activeStartAt: Date?
    private var activeLocation: CLLocation?

    private var lastEmittedAt: Date?
    private var lastEmittedLocation: CLLocation?
    private var heartbeatTimer: Timer?

    private var lastLocationForPing: CLLocation?
    private let pingIntervalSeconds: TimeInterval = 270 // Recommended 270s (~4.5m) batch flush
    private let sampleIntervalSeconds: TimeInterval = 15 // Periodic ~15s sampling (including stationary)
    private let batchPointGapSeconds: TimeInterval = 10
    private let moveThresholdMeters: CLLocationDistance = 50
    private let maxEnqueueAccuracyMeters: CLLocationAccuracy = 50
    private let maxBatchItems = 30
    private let maxOfflinePingQueue = 2000
    private var pingTimer: Timer?
    private var sampleTimer: Timer?
    private var pathMonitor: NWPathMonitor?
    private var lastCapturedLocation: CLLocation?
    private var lastBufferedLocation: CLLocation?
    private var capturedStationaryForCurrentLocation = false
    private var isAppInForeground: Bool = true

    private let maxAccuracy: CLLocationAccuracy = 50
    private let breakHysteresis = 1.6

    init(messenger: FlutterBinaryMessenger) {
        methodChannel = FlutterMethodChannel(name: "propcare/tracking", binaryMessenger: messenger)
        eventChannel = FlutterEventChannel(name: "propcare/tracking_events", binaryMessenger: messenger)
        super.init()

        UIDevice.current.isBatteryMonitoringEnabled = true

        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isAppInForeground = true
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isAppInForeground = false
        }

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = distanceFilter
        manager.activityType = .otherNavigation
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = false
        // Do NOT enable allowsBackgroundLocationUpdates until authorized + tracking starts.
        // Setting it unconditionally at launch can assert/crash on iOS.

        restoreConfig()
        restoreState()
        startNetworkMonitor()

        if defaults.bool(forKey: Keys.tracking) {
            manager.showsBackgroundLocationIndicator = true
            applyBackgroundLocationUpdatesIfAllowed()
            manager.startUpdatingLocation()
            if CLLocationManager.significantLocationChangeMonitoringAvailable() {
                manager.startMonitoringSignificantLocationChanges()
            }
            startHeartbeat()
            startPingTimer()
        }

        eventChannel.setStreamHandler(self)
        methodChannel.setMethodCallHandler { [weak self] call, result in
            self?.handle(call, result: result)
        }
    }

    // ── FlutterStreamHandler ─────────────────────────────────────────────────

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sink = events
        emitStatus(defaults.bool(forKey: Keys.tracking))
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        sink = nil
        return nil
    }

    // ── MethodChannel ────────────────────────────────────────────────────────

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "startTracking":
            start(call, result: result)
        case "stopTracking":
            stop(result: result)
        case "updateConfig":
            updateConfig(call, result: result)
        case "setAppInForeground":
            if let args = call.arguments as? [String: Any], let fg = args["isForeground"] as? Bool {
                isAppInForeground = fg
            }
            result(true)
        case "isTracking":
            result(defaults.bool(forKey: Keys.tracking))
        case "getStatus":
            result(status())
        case "getPendingRecords":
            result(TrackingStore.shared.records())
        case "ackPendingRecords":
            let args = call.arguments as? [String: Any]
            let ids = Set((args?["ids"] as? [String]) ?? [])
            TrackingStore.shared.ack(ids: ids)
            result(true)
        case "getPendingBackgroundPings":
            let queue = defaults.array(forKey: Keys.pendingPings) as? [[String: Any]] ?? []
            result(queue)
        case "ackPendingBackgroundPings":
            let args = call.arguments as? [String: Any]
            let ids = Set((args?["ids"] as? [String]) ?? [])
            if !ids.isEmpty {
                var queue = defaults.array(forKey: Keys.pendingPings) as? [[String: Any]] ?? []
                queue.removeAll { item in
                    guard let id = item["id"] as? String else { return false }
                    return ids.contains(id)
                }
                defaults.set(queue, forKey: Keys.pendingPings)
            }
            result(true)
        case "clearPendingBackgroundPings":
            let args = call.arguments as? [String: Any]
            let cutoffMs = (args?["cutoffMs"] as? NSNumber)?.doubleValue
            let activeSessionId = args?["sessionId"] as? String
            clearPendingBackgroundPingsQueue(cutoffMs: cutoffMs, activeSessionId: activeSessionId)
            result(true)
        case "getBatteryLevel":
            result(batteryLevel())
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func start(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let requested = args["sessionId"] as? String,
              !requested.isEmpty
        else {
            result(FlutterError(code: "invalid_config", message: "A tracking session id is required.", details: nil))
            return
        }

        let previousActivityId = defaults.string(forKey: Keys.activityId) ?? ""
        sessionId = requested
        let newActivityId = (args["activityId"] as? String) ?? previousActivityId
        if !newActivityId.isEmpty && !previousActivityId.isEmpty && newActivityId != previousActivityId {
            clearPendingBackgroundPingsQueue(cutoffMs: nil, activeSessionId: newActivityId)
            defaults.removeObject(forKey: Keys.lastPingAt)
            defaults.removeObject(forKey: Keys.lastBufferedPingAt)
        }
        employeeId = (args["employeeId"] as? String) ?? ""
        platform = (args["platform"] as? String) ?? "ios"
        if let value = args["intervalMs"] as? NSNumber {
            intervalMs = max(1, value.doubleValue / 1000)
        }
        if let value = args["distanceFilterMeters"] as? NSNumber {
            distanceFilter = max(0, value.doubleValue)
        }
        if let value = args["stationaryRadiusMeters"] as? NSNumber {
            stationaryRadius = max(1, value.doubleValue)
        }
        if let value = args["stationarySeconds"] as? NSNumber {
            stationarySeconds = max(1, value.doubleValue)
        }
        if let actId = args["activityId"] as? String {
            defaults.set(actId, forKey: Keys.activityId)
        }
        if let site = args["siteId"] as? String {
            defaults.set(site, forKey: Keys.siteId)
        }
        if let base = args["baseUrl"] as? String {
            defaults.set(base, forKey: Keys.baseUrl)
        }
        if let cookie = args["sessionCookie"] as? String {
            defaults.set(cookie, forKey: Keys.sessionCookie)
        }
        if let csrf = args["csrfToken"] as? String {
            defaults.set(csrf, forKey: Keys.csrfToken)
        }
        if let token = args["authToken"] as? String {
            defaults.set(token, forKey: Keys.authToken)
        }
        if let orig = args["origin"] as? String {
            defaults.set(orig, forKey: Keys.origin)
        }

        guard CLLocationManager.locationServicesEnabled() else {
            emitError("Location services are turned off. Enable GPS to keep tracking.")
            result(false)
            return
        }

        // Reset stationary state so previous session holds never leak or backdate into the new session
        anchor = nil
        anchorSince = nil
        lastInsideAt = nil
        activeId = nil
        activeStartAt = nil
        activeLocation = nil
        lastCapturedLocation = nil
        capturedStationaryForCurrentLocation = false
        clearState()

        saveConfig()
        defaults.set(true, forKey: Keys.tracking)
        manager.distanceFilter = distanceFilter
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        applyBackgroundLocationUpdatesIfAllowed()

        requestAuthorizationIfNeeded()
        manager.startUpdatingLocation()
        if CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.startMonitoringSignificantLocationChanges()
        }
        startHeartbeat()
        startPingTimer()
        // Only seed with cached location if it is fresh (< 30 seconds old)
        if let last = manager.location, abs(Date().timeIntervalSince(last.timestamp)) < 30 {
            handleLocation(last)
        }
        emitStatus(true)
        result(true)
    }

    private func stop(result: @escaping FlutterResult) {
        stopHeartbeat()
        stopPingTimer()
        manager.stopUpdatingLocation()
        if CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.stopMonitoringSignificantLocationChanges()
        }
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
        flushStationaryOnStop()
        anchor = nil
        anchorSince = nil
        lastInsideAt = nil
        activeId = nil
        activeStartAt = nil
        activeLocation = nil
        lastCapturedLocation = nil
        capturedStationaryForCurrentLocation = false
        clearState()
        defaults.set(false, forKey: Keys.tracking)
        defaults.removeObject(forKey: Keys.activityId)
        defaults.removeObject(forKey: Keys.siteId)
        defaults.removeObject(forKey: Keys.lastLat)
        defaults.removeObject(forKey: Keys.lastLng)
        defaults.removeObject(forKey: Keys.pendingPings)
        defaults.removeObject(forKey: Keys.lastPingAt)
        defaults.removeObject(forKey: Keys.lastBufferedPingAt)
        emitStatus(false)
        result(true)
    }

    private func updateConfig(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any] else {
            result(true)
            return
        }
        if let actId = args["activityId"] as? String {
            defaults.set(actId, forKey: Keys.activityId)
        }
        if let site = args["siteId"] as? String {
            defaults.set(site, forKey: Keys.siteId)
        }
        if let base = args["baseUrl"] as? String {
            defaults.set(base, forKey: Keys.baseUrl)
        }
        if let cookie = args["sessionCookie"] as? String {
            defaults.set(cookie, forKey: Keys.sessionCookie)
        }
        if let csrf = args["csrfToken"] as? String {
            defaults.set(csrf, forKey: Keys.csrfToken)
        }
        if let token = args["authToken"] as? String {
            defaults.set(token, forKey: Keys.authToken)
        }
        if let orig = args["origin"] as? String {
            defaults.set(orig, forKey: Keys.origin)
        }
        if let lastPing = args["lastPingAt"] as? Double {
            defaults.set(lastPing, forKey: Keys.lastPingAt)
        }
        if let isFg = args["isAppInForeground"] as? Bool {
            isAppInForeground = isFg
        }
        result(true)
    }

    private func status() -> [String: Any] {
        [
            "tracking": defaults.bool(forKey: Keys.tracking),
            "sessionId": defaults.string(forKey: Keys.sessionId) ?? NSNull(),
            "employeeId": defaults.string(forKey: Keys.employeeId) ?? NSNull(),
            "lastFixAt": defaults.integer(forKey: Keys.lastFixAt),
            "provider": defaults.string(forKey: Keys.provider) ?? NSNull(),
            "queueSize": TrackingStore.shared.count(),
        ]
    }

    private func requestAuthorizationIfNeeded() {
        if #available(iOS 14.0, *) {
            switch manager.authorizationStatus {
            case .notDetermined, .authorizedWhenInUse:
                manager.requestAlwaysAuthorization()
            default:
                break
            }
        } else {
            if CLLocationManager.authorizationStatus() == .notDetermined {
                manager.requestAlwaysAuthorization()
            }
        }
    }

    /// Enables background location only when permission allows it.
    /// Always is preferred; WhenInUse still allows foreground updates without the BG flag.
    private func applyBackgroundLocationUpdatesIfAllowed() {
        let status: CLAuthorizationStatus
        if #available(iOS 14.0, *) {
            status = manager.authorizationStatus
        } else {
            status = CLLocationManager.authorizationStatus()
        }

        switch status {
        case .authorizedAlways:
            manager.allowsBackgroundLocationUpdates = true
        default:
            manager.allowsBackgroundLocationUpdates = false
        }
    }

    // ── CLLocationManagerDelegate ────────────────────────────────────────────

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if #available(iOS 14.0, *) {
            switch manager.authorizationStatus {
            case .denied, .restricted:
                manager.allowsBackgroundLocationUpdates = false
                emitError("Location permission was denied. Open Settings to allow tracking.")
            case .authorizedAlways, .authorizedWhenInUse:
                if defaults.bool(forKey: Keys.tracking) {
                    applyBackgroundLocationUpdatesIfAllowed()
                    manager.startUpdatingLocation()
                }
            default:
                break
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
        if status == .denied || status == .restricted {
            manager.allowsBackgroundLocationUpdates = false
            emitError("Location permission was denied. Open Settings to allow tracking.")
        } else if status == .authorizedAlways || status == .authorizedWhenInUse {
            if defaults.bool(forKey: Keys.tracking) {
                applyBackgroundLocationUpdatesIfAllowed()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for location in locations {
            handleLocation(location)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard let clError = error as? CLError else { return }
        switch clError.code {
        case .denied:
            emitError("Location permission was revoked. Background tracking is paused.")
        case .locationUnknown:
            break
        default:
            emitError(clError.localizedDescription)
        }
    }

    // ── Record pipeline ──────────────────────────────────────────────────────

    private func handleLocation(_ location: CLLocation) {
        let now = location.timestamp

        // Core Location can replay cached fixes; keep the stream clean.
        if let lastAt = lastEmittedAt, abs(now.timeIntervalSince(lastAt)) < 1.5,
           let previous = lastEmittedLocation, previous.distance(from: location) < 2 {
            return
        }
        lastEmittedAt = now
        lastEmittedLocation = location

        handleStationary(location, now: now)

        let stationary = activeId != nil || (location.speed >= 0 && location.speed < 0.5)

        // Capture all location fixes without stationary hold suppression so backend computes halt/travel
        let distFromLastCaptured = lastCapturedLocation != nil ? location.distance(from: lastCapturedLocation!) : Double.greatestFiniteMagnitude
        let timeFromLastFix = defaults.integer(forKey: Keys.lastFixAt) > 0
            ? abs(now.timeIntervalSince1970 - Double(defaults.integer(forKey: Keys.lastFixAt)) / 1000.0)
            : Double.greatestFiniteMagnitude
        let shouldCaptureToLocalDb = distFromLastCaptured >= distanceFilter || timeFromLastFix >= batchPointGapSeconds

        var record: [String: Any] = [
            "type": "location",
            "id": UUID().uuidString,
            "employeeId": employeeId,
            "sessionId": sessionId,
            "latitude": location.coordinate.latitude,
            "longitude": location.coordinate.longitude,
            "accuracy": location.horizontalAccuracy,
            "battery": batteryLevel(),
            "platform": "ios",
            "movementStatus": stationary ? "stationary" : "moving",
            "recordedAt": milliseconds(now),
            "source": "native",
        ]
        record["speed"] = location.speed >= 0 ? location.speed : NSNull()
        record["bearing"] = location.course >= 0 ? location.course : NSNull()

        if shouldCaptureToLocalDb {
            lastCapturedLocation = location
            TrackingStore.shared.append(record)
        }
        sink?(record)
        defaults.set(milliseconds(now), forKey: Keys.lastFixAt)
        defaults.set(providerName(location), forKey: Keys.provider)

        // ── Native background batch buffer + 270s flush to API ────────────────
        lastLocationForPing = location
        if abs(location.coordinate.latitude) > 0.0001 || abs(location.coordinate.longitude) > 0.0001 {
            defaults.set(location.coordinate.latitude, forKey: Keys.lastLat)
            defaults.set(location.coordinate.longitude, forKey: Keys.lastLng)
        }
        if !isAppInForeground {
            enqueueBackgroundPingItem(location)
            let lastPing = defaults.double(forKey: Keys.lastPingAt)
            let nowMs = Date().timeIntervalSince1970 * 1000
            if lastPing == 0 || (nowMs - lastPing) >= (pingIntervalSeconds * 1000) {
                flushBackgroundPingBatch(fallbackLocation: location)
            }
        }
    }

    // ── Native background location pings ─────────────────────────────────────

    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if !self.isAppInForeground && self.defaults.bool(forKey: Keys.tracking) {
                    self.flushBackgroundPingBatch(fallbackLocation: self.lastLocationForPing)
                }
            }
        }
        monitor.start(queue: DispatchQueue.global(qos: .utility))
        pathMonitor = monitor
    }

    private func startPingTimer() {
        stopPingTimer()
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.sampleTimer = Timer.scheduledTimer(withTimeInterval: self.sampleIntervalSeconds, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                if !self.isAppInForeground && self.defaults.bool(forKey: Keys.tracking) {
                    self.enqueueBackgroundPingItem(self.lastLocationForPing ?? self.manager.location)
                }
            }
            self.pingTimer = Timer.scheduledTimer(withTimeInterval: self.pingIntervalSeconds, repeats: true) { [weak self] _ in
                self?.triggerBackgroundPing()
            }
        }
    }

    private func stopPingTimer() {
        sampleTimer?.invalidate()
        sampleTimer = nil
        pingTimer?.invalidate()
        pingTimer = nil
    }

    private func parseIsoUtcMs(_ iso: String?) -> Double? {
        guard let iso = iso, !iso.isEmpty else { return nil }
        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso1.date(from: iso) {
            return date.timeIntervalSince1970 * 1000
        }
        let iso2 = ISO8601DateFormatter()
        iso2.formatOptions = [.withInternetDateTime]
        if let date = iso2.date(from: iso) {
            return date.timeIntervalSince1970 * 1000
        }
        return nil
    }

    private func clearPendingBackgroundPingsQueue(cutoffMs: Double?, activeSessionId: String?) {
        if cutoffMs == nil && (activeSessionId == nil || activeSessionId!.isEmpty) {
            defaults.removeObject(forKey: Keys.pendingPings)
            return
        }
        var queue = defaults.array(forKey: Keys.pendingPings) as? [[String: Any]] ?? []
        queue.removeAll { item in
            if let activeSession = activeSessionId, !activeSession.isEmpty,
               let itemSession = item["sessionId"] as? String, !itemSession.isEmpty,
               itemSession != activeSession {
                return true
            }
            if let cutoffMs = cutoffMs,
               let geo = item["geo"] as? [String: Any],
               let capMs = parseIsoUtcMs(geo["capturedAt"] as? String),
               capMs <= cutoffMs {
                return true
            }
            return false
        }
        defaults.set(queue, forKey: Keys.pendingPings)
    }

    private func isoUtcString(_ date: Date = Date()) -> String {
        let isoFormatter = DateFormatter()
        isoFormatter.locale = Locale(identifier: "en_US_POSIX")
        isoFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        isoFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        return isoFormatter.string(from: date)
    }

    private func enqueueBackgroundPingItem(_ location: CLLocation?) {
        let nowMs = Date().timeIntervalSince1970 * 1000
        let lastBufferedAt = defaults.double(forKey: Keys.lastBufferedPingAt)
        var movedMeaningfully = false
        if let loc = location, let prev = lastBufferedLocation,
           loc.distance(from: prev) >= moveThresholdMeters {
            movedMeaningfully = true
        }
        if lastBufferedAt > 0 && (nowMs - lastBufferedAt) < (batchPointGapSeconds * 1000) && !movedMeaningfully {
            return
        }
        // Drop poor GPS fixes before buffering (check-in/out use separate attendance APIs).
        if let loc = location, loc.horizontalAccuracy > maxEnqueueAccuracyMeters {
            return
        }
        if let loc = location,
           abs(loc.coordinate.latitude) > 0.0001 || abs(loc.coordinate.longitude) > 0.0001 {
            lastBufferedLocation = loc
        }

        let authStatus = CLLocationManager.authorizationStatus()
        let permGranted = authStatus == .authorizedAlways || authStatus == .authorizedWhenInUse
        let gpsOn = CLLocationManager.locationServicesEnabled() && permGranted && location != nil

        var geo: [String: Any] = [
            "capturedAt": isoUtcString(),
            "locationPermission": permGranted ? (CLLocationManager.locationServicesEnabled() ? "granted" : "gps_off") : "denied",
        ]
        let battery = batteryLevel()
        if battery >= 0 {
            geo["batteryPercent"] = battery
        }
        if gpsOn, let loc = location {
            defaults.set(loc.coordinate.latitude, forKey: Keys.lastLat)
            defaults.set(loc.coordinate.longitude, forKey: Keys.lastLng)
            geo["latitude"] = loc.coordinate.latitude
            geo["longitude"] = loc.coordinate.longitude
            geo["accuracy"] = max(1.0, loc.horizontalAccuracy)
            geo["mockLocation"] = false
        } else {
            let fallbackLoc = location ?? lastLocationForPing ?? lastCapturedLocation ?? activeLocation ?? manager.location
            if let prev = fallbackLoc,
               abs(prev.coordinate.latitude) > 0.0001 || abs(prev.coordinate.longitude) > 0.0001 {
                geo["latitude"] = prev.coordinate.latitude
                geo["longitude"] = prev.coordinate.longitude
            } else if let prevLat = defaults.object(forKey: Keys.lastLat) as? Double,
                      let prevLng = defaults.object(forKey: Keys.lastLng) as? Double,
                      abs(prevLat) > 0.0001 || abs(prevLng) > 0.0001 {
                geo["latitude"] = prevLat
                geo["longitude"] = prevLng
            }
        }

        let actKey = defaults.string(forKey: Keys.activityId) ?? ""
        let siteKey = defaults.string(forKey: Keys.siteId) ?? ""
        let currentSessionKey = !actKey.isEmpty
            ? actKey
            : (!siteKey.isEmpty ? siteKey : sessionId)

        var item: [String: Any] = [
            "id": UUID().uuidString,
            "gpsEnabled": gpsOn,
            "geo": geo,
        ]
        if !currentSessionKey.isEmpty {
            item["sessionId"] = currentSessionKey
        }

        var queue = defaults.array(forKey: Keys.pendingPings) as? [[String: Any]] ?? []
        queue.append(item)
        if queue.count > maxOfflinePingQueue {
            queue.removeFirst(queue.count - maxOfflinePingQueue)
        }
        defaults.set(queue, forKey: Keys.pendingPings)
        defaults.set(nowMs, forKey: Keys.lastBufferedPingAt)
    }

    private func triggerBackgroundPing() {
        guard !isAppInForeground else { return }
        guard defaults.bool(forKey: Keys.tracking) else { return }
        let loc = lastLocationForPing ?? manager.location
        enqueueBackgroundPingItem(loc)
        flushBackgroundPingBatch(fallbackLocation: loc)
    }

    private func flushBackgroundPingBatch(fallbackLocation: CLLocation?) {
        if isAppInForeground {
            print("[LocationTracking] App in foreground; skipping native Swift ping (handled by Flutter).")
            return
        }

        let siteId = defaults.string(forKey: Keys.siteId) ?? ""
        let activityId = defaults.string(forKey: Keys.activityId) ?? ""
        let sessionKey = defaults.string(forKey: Keys.sessionId) ?? sessionId
        guard defaults.bool(forKey: Keys.tracking) ||
                !siteId.isEmpty ||
                !activityId.isEmpty ||
                !sessionKey.isEmpty else { return }

        let nowMs = Date().timeIntervalSince1970 * 1000
        let lastPing = defaults.double(forKey: Keys.lastPingAt)
        if lastPing > 0 && (nowMs - lastPing) < 180_000 {
            print("[LocationTracking] Skipping Swift batch ping: last ping was \((nowMs - lastPing)/1000)s ago (< 180s limit).")
            return
        }

        var rawQueue = defaults.array(forKey: Keys.pendingPings) as? [[String: Any]] ?? []
        if rawQueue.isEmpty, let loc = fallbackLocation {
            enqueueBackgroundPingItem(loc)
            rawQueue = defaults.array(forKey: Keys.pendingPings) as? [[String: Any]] ?? []
        }
        guard !rawQueue.isEmpty else { return }

        let activeSessionKey = !activityId.isEmpty
            ? activityId
            : (!siteId.isEmpty ? siteId : sessionKey)

        var selectedItems: [[String: Any]] = []
        var sentIds = Set<String>()
        var firstSentId: String? = nil
        var remainingQueue: [[String: Any]] = []
        var maxSentCapturedAtMs: Double = 0
        var lastAcceptedMs: Double = 0
        var lastAcceptedGps: Bool?
        var lastAcceptedLoc: CLLocation?
        var queuePruned = false

        for item in rawQueue {
            if let itemSession = item["sessionId"] as? String,
               !itemSession.isEmpty,
               !activeSessionKey.isEmpty,
               itemSession != activeSessionKey {
                queuePruned = true
                continue
            }
            if selectedItems.count >= maxBatchItems {
                remainingQueue.append(item)
                continue
            }

            let gps = (item["gpsEnabled"] as? Bool) ?? true
            var geo = item["geo"] as? [String: Any] ?? [:]
            let lat = (geo["latitude"] as? NSNumber)?.doubleValue
            let lng = (geo["longitude"] as? NSNumber)?.doubleValue
            if gps {
                guard let lat = lat, let lng = lng, (abs(lat) > 0.0001 || abs(lng) > 0.0001) else {
                    queuePruned = true
                    continue
                }
                let acc = (geo["accuracy"] as? NSNumber)?.doubleValue ?? 0
                if acc <= 0 { geo["accuracy"] = 1.0 }
            }

            let capMs = parseIsoUtcMs(geo["capturedAt"] as? String) ?? 0
            // Server requires batch to start >= ~30s by capturedAt after lastPingAt
            if lastAcceptedGps == nil && lastPing > 0 && capMs > 0 && ((capMs - lastPing) / 1000.0) < batchPointGapSeconds {
                queuePruned = true
                continue
            }
            if let prevGps = lastAcceptedGps, capMs > 0, lastAcceptedMs > 0 {
                let timeDiffSec = (capMs - lastAcceptedMs) / 1000.0
                var movedMeters: CLLocationDistance = 0
                if gps && prevGps, let prevLoc = lastAcceptedLoc, let lat = lat, let lng = lng {
                    movedMeters = prevLoc.distance(from: CLLocation(latitude: lat, longitude: lng))
                }
                if gps == prevGps && timeDiffSec < batchPointGapSeconds && movedMeters < moveThresholdMeters {
                    queuePruned = true
                    continue
                }
            }

            remainingQueue.append(item)
            if let id = item["id"] as? String, !id.isEmpty {
                if firstSentId == nil { firstSentId = id }
                sentIds.insert(id)
            }
            if capMs > maxSentCapturedAtMs {
                maxSentCapturedAtMs = capMs
            }
            selectedItems.append([
                "gpsEnabled": gps,
                "geo": geo,
            ])
            lastAcceptedMs = capMs
            lastAcceptedGps = gps
            if let lat = lat, let lng = lng {
                lastAcceptedLoc = CLLocation(latitude: lat, longitude: lng)
            }
        }

        if queuePruned {
            defaults.set(remainingQueue, forKey: Keys.pendingPings)
        }
        guard !selectedItems.isEmpty else { return }
        let batchCount = selectedItems.count
        let itemsToSend = selectedItems

        let rawBase = defaults.string(forKey: Keys.baseUrl) ?? "https://governance.digilogy.dev/api"
        let cleanBase = rawBase.hasSuffix("/") ? rawBase : "\(rawBase)/"
        let normalizedBase = cleanBase.hasSuffix("api/") ? cleanBase : "\(cleanBase)api/"
        guard let url = URL(string: "\(normalizedBase)attendance/pings") else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("1", forHTTPHeaderField: "X-PropCare-Request")

        let origin = defaults.string(forKey: Keys.origin) ?? "https://governance.digilogy.dev"
        request.setValue(origin, forHTTPHeaderField: "Origin")

        if let sessionCookie = defaults.string(forKey: Keys.sessionCookie), !sessionCookie.isEmpty {
            let cookie = sessionCookie.hasPrefix("pc_session=") ? sessionCookie : "pc_session=\(sessionCookie)"
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        if let csrf = defaults.string(forKey: Keys.csrfToken), !csrf.isEmpty {
            request.setValue(csrf, forHTTPHeaderField: "X-CSRF-Token")
        }
        if let token = defaults.string(forKey: Keys.authToken), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let device: [String: Any] = [
            "model": UIDevice.current.model,
            "make": "Apple",
            "platform": "ios",
            "osVersion": UIDevice.current.systemVersion,
            "appVersion": appVersion,
        ]
        let payload: [String: Any] = [
            "device": device,
            "items": itemsToSend,
        ]

        guard let httpBody = try? JSONSerialization.data(withJSONObject: payload) else { return }
        request.httpBody = httpBody

        let label = !sessionKey.isEmpty
            ? sessionKey
            : (!siteId.isEmpty ? siteId : (!activityId.isEmpty ? activityId : "duty"))
        print("📤 [PING REQUEST] POST \(url.absoluteString) | items=\(batchCount) | key=\(label)")
        let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            let responseBody = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if let httpResponse = response as? HTTPURLResponse {
                let statusCode = httpResponse.statusCode
                let succeeded = (statusCode == 200 || statusCode == 201)
                self.defaults.set(statusCode, forKey: Keys.lastPingStatusCode)
                self.defaults.set(succeeded, forKey: Keys.lastPingSucceeded)
                self.defaults.set(responseBody, forKey: Keys.lastPingResponse)

                let json = (try? JSONSerialization.jsonObject(with: data ?? Data())) as? [String: Any]
                let topLastPing = json?["lastPingAt"] as? String
                let nestedLastPing = (json?["tracking"] as? [String: Any])?["lastPingAt"] as? String
                let serverLastPingMs = self.parseIsoUtcMs(topLastPing ?? nestedLastPing)

                if succeeded {
                    let savedCount = (json?["count"] as? NSNumber)?.intValue
                    let cutoffMs = serverLastPingMs ?? (maxSentCapturedAtMs > 0 ? maxSentCapturedAtMs : nil)
                    var currentQueue = self.defaults.array(forKey: Keys.pendingPings) as? [[String: Any]] ?? []
                    if !sentIds.isEmpty || cutoffMs != nil {
                        currentQueue.removeAll { item in
                            if let id = item["id"] as? String, sentIds.contains(id) {
                                return true
                            }
                            if let cutoffMs = cutoffMs,
                               let geo = item["geo"] as? [String: Any],
                               let capMs = self.parseIsoUtcMs(geo["capturedAt"] as? String),
                               capMs <= cutoffMs {
                                return true
                            }
                            return false
                        }
                    } else if currentQueue.count >= batchCount {
                        currentQueue.removeFirst(batchCount)
                    } else {
                        currentQueue.removeAll()
                    }
                    self.defaults.set(currentQueue, forKey: Keys.pendingPings)
                    // Backend rule: count == 0 means all skipped (stale) -> clear up to lastPingAt, no 180s backoff.
                    if savedCount == 0 {
                        self.defaults.removeObject(forKey: Keys.lastPingAt)
                    } else {
                        self.defaults.set(Date().timeIntervalSince1970 * 1000, forKey: Keys.lastPingAt)
                    }
                    print("📥 [PING RESPONSE] POST /api/attendance/pings | Status: \(statusCode) | Succeeded: true (count=\(savedCount?.description ?? "n/a")) | Items: \(batchCount) (\(label)) | Body: \(responseBody)")
                } else if statusCode == 409 {
                    self.clearPendingBackgroundPingsQueue(cutoffMs: nil, activeSessionId: nil)
                    self.defaults.set(false, forKey: Keys.tracking)
                    DispatchQueue.main.async {
                        self.stopPingTimer()
                        self.stopHeartbeat()
                        self.manager.stopUpdatingLocation()
                        self.manager.allowsBackgroundLocationUpdates = false
                    }
                    print("📥 [PING RESPONSE] POST /api/attendance/pings | Status: 409 | Succeeded: false (NO_OPEN_SESSION) — cleared queue & stopped tracking | Body: \(responseBody)")
                } else if statusCode == 422 {
                    self.clearPendingBackgroundPingsQueue(cutoffMs: serverLastPingMs, activeSessionId: nil)
                    var currentQueue = self.defaults.array(forKey: Keys.pendingPings) as? [[String: Any]] ?? []
                    currentQueue.removeAll { item in
                        guard let id = item["id"] as? String else { return false }
                        return sentIds.contains(id)
                    }
                    self.defaults.set(currentQueue, forKey: Keys.pendingPings)
                    print("📥 [PING RESPONSE] POST /api/attendance/pings | Status: 422 | Succeeded: false (VALIDATION_OR_STALE) — dropped rejected batch | Body: \(responseBody)")
                } else if statusCode == 429 {
                    if let serverLastPingMs = serverLastPingMs {
                        self.clearPendingBackgroundPingsQueue(cutoffMs: serverLastPingMs, activeSessionId: nil)
                    }
                    let lowerBody = responseBody.lowercased()
                    let isBatchTooSoon = lowerBody.contains("starts too soon") ||
                        (lowerBody.contains("too soon") && lowerBody.contains("capturedat"))
                    if isBatchTooSoon, let firstId = firstSentId {
                        var currentQueue = self.defaults.array(forKey: Keys.pendingPings) as? [[String: Any]] ?? []
                        currentQueue.removeAll { ($0["id"] as? String) == firstId }
                        self.defaults.set(currentQueue, forKey: Keys.pendingPings)
                        self.defaults.removeObject(forKey: Keys.lastPingAt)
                    } else {
                        self.defaults.set(Date().timeIntervalSince1970 * 1000, forKey: Keys.lastPingAt)
                    }
                    print("❌ [PING RESPONSE] POST /api/attendance/pings | Status: 429 | Succeeded: false (\(isBatchTooSoon ? "BATCH_TOO_SOON_30S" : "RATE_LIMITED")) | Items: \(batchCount) (\(label)) | Body: \(responseBody)")
                } else {
                    print("📥 [PING RESPONSE] POST /api/attendance/pings | Status: \(statusCode) | Succeeded: false | Items: \(batchCount) (\(label)) | Body: \(responseBody)")
                }
            } else {
                let errMsg = error?.localizedDescription ?? "Unknown network error"
                self.defaults.set(-1, forKey: Keys.lastPingStatusCode)
                self.defaults.set(false, forKey: Keys.lastPingSucceeded)
                self.defaults.set(errMsg, forKey: Keys.lastPingResponse)
                print("📥 [PING RESPONSE] POST /api/attendance/pings | Status: nil | Succeeded: false (EXCEPTION) | Items: \(batchCount) (\(label)) | Error: \(errMsg) | Body: \(responseBody)")
            }
        }
        task.resume()
    }

    private func handleStationary(_ location: CLLocation, now: Date) {
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= maxAccuracy else { return }

        guard let anchor, let since = anchorSince else {
            setAnchor(location, now: now)
            saveState()
            return
        }
        if now < since { return }

        let distance = anchor.distance(from: location)
        if distance <= stationaryRadius * breakHysteresis {
            lastInsideAt = now
            if activeId == nil && now.timeIntervalSince(since) >= stationarySeconds {
                activeId = UUID().uuidString
                activeStartAt = since
                activeLocation = anchor
                emitStationary("stationary_started", now: now, endAt: nil, duration: 0, status: "active")
            } else if activeId != nil {
                let duration = Int(now.timeIntervalSince(activeStartAt ?? since))
                emitStationary("stationary_updated", now: now, endAt: now, duration: duration, status: "active")
            }
        } else {
            let end = lastInsideAt ?? now
            let held = end.timeIntervalSince(since)
            if activeId != nil {
                let duration = max(Int(stationarySeconds), Int(end.timeIntervalSince(activeStartAt ?? end)))
                emitStationary("stationary_completed", now: now, endAt: end, duration: duration, status: "completed")
                activeId = nil
                activeStartAt = nil
                activeLocation = nil
            } else if held >= stationarySeconds {
                activeId = UUID().uuidString
                activeStartAt = since
                activeLocation = anchor
                let duration = max(Int(stationarySeconds), Int(held))
                emitStationary("stationary_completed", now: now, endAt: end, duration: duration, status: "completed")
                activeId = nil
                activeStartAt = nil
                activeLocation = nil
            }
            setAnchor(location, now: now)
        }
        saveState()
    }

    private func setAnchor(_ location: CLLocation, now: Date) {
        anchor = location
        anchorSince = now
        lastInsideAt = now
    }

    private func startHeartbeat() {
        stopHeartbeat()
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
                self?.checkStationaryHeartbeat()
            }
        }
    }

    private func stopHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
    }

    private func checkStationaryHeartbeat() {
        guard defaults.bool(forKey: Keys.tracking) else { return }
        guard let anchor = anchor, let since = anchorSince else { return }
        let now = Date()
        if now < since { return }

        let held = now.timeIntervalSince(since)
        if held >= stationarySeconds {
            if activeId == nil {
                activeId = UUID().uuidString
                activeStartAt = since
                activeLocation = anchor
                emitStationary("stationary_started", now: now, endAt: nil, duration: 0, status: "active")
            } else if let start = activeStartAt {
                let duration = Int(now.timeIntervalSince(start))
                emitStationary("stationary_updated", now: now, endAt: now, duration: duration, status: "active")
            }
            saveState()
        }
    }

    private func flushStationaryOnStop() {
        let now = Date()
        if activeId != nil {
            let end = lastInsideAt ?? now
            let duration = max(Int(stationarySeconds), Int(end.timeIntervalSince(activeStartAt ?? end)))
            emitStationary("stationary_completed", now: now, endAt: end, duration: duration, status: "completed")
            activeId = nil
            activeStartAt = nil
            activeLocation = nil
        } else if let since = anchorSince, let anchor = anchor {
            let end = lastInsideAt ?? now
            let held = end.timeIntervalSince(since)
            if held >= stationarySeconds {
                activeId = UUID().uuidString
                activeStartAt = since
                activeLocation = anchor
                let duration = max(Int(stationarySeconds), Int(held))
                emitStationary("stationary_completed", now: now, endAt: end, duration: duration, status: "completed")
                activeId = nil
                activeStartAt = nil
                activeLocation = nil
            }
        }
        saveState()
    }

    private func emitStationary(
        _ type: String,
        now: Date,
        endAt: Date?,
        duration: Int,
        status: String
    ) {
        guard let id = activeId, let start = activeStartAt else { return }
        let point = activeLocation ?? anchor
        var event: [String: Any] = [
            "type": type,
            "id": id,
            "employeeId": employeeId,
            "sessionId": sessionId,
            "latitude": point?.coordinate.latitude ?? 0,
            "longitude": point?.coordinate.longitude ?? 0,
            "startAt": milliseconds(start),
            "durationSeconds": max(0, duration),
            "accuracy": point?.horizontalAccuracy ?? 0,
            "battery": batteryLevel(),
            "status": status,
            "radiusMeters": stationaryRadius,
            "recordedAt": milliseconds(now),
            "source": "native",
        ]
        if let endAt {
            event["endAt"] = milliseconds(endAt)
        }
        TrackingStore.shared.append(event)
        sink?(event)
    }

    // ── Persistence ──────────────────────────────────────────────────────────

    private func saveConfig() {
        defaults.set(sessionId, forKey: Keys.sessionId)
        defaults.set(employeeId, forKey: Keys.employeeId)
        defaults.set(platform, forKey: Keys.platform)
        defaults.set(Int(intervalMs * 1000), forKey: Keys.interval)
        defaults.set(distanceFilter, forKey: Keys.distanceFilter)
        defaults.set(stationaryRadius, forKey: Keys.stationaryRadius)
        defaults.set(Int(stationarySeconds), forKey: Keys.stationarySeconds)
        if defaults.object(forKey: Keys.startedAt) == nil {
            defaults.set(milliseconds(Date()), forKey: Keys.startedAt)
        }
    }

    private func restoreConfig() {
        sessionId = defaults.string(forKey: Keys.sessionId) ?? ""
        employeeId = defaults.string(forKey: Keys.employeeId) ?? ""
        platform = defaults.string(forKey: Keys.platform) ?? "ios"
        let storedInterval = defaults.integer(forKey: Keys.interval)
        if storedInterval > 0 {
            intervalMs = TimeInterval(storedInterval) / 1000
        }
        let storedFilter = defaults.double(forKey: Keys.distanceFilter)
        if storedFilter > 0 {
            distanceFilter = storedFilter
            manager.distanceFilter = storedFilter
        }
        let storedRadius = defaults.double(forKey: Keys.stationaryRadius)
        if storedRadius > 0 { stationaryRadius = storedRadius }
        let storedSeconds = defaults.integer(forKey: Keys.stationarySeconds)
        if storedSeconds > 0 { stationarySeconds = TimeInterval(storedSeconds) }
    }

    private func saveState() {
        var state: [String: Any] = [
            "anchorSince": anchorSince.map(milliseconds) ?? NSNull(),
            "lastInsideAt": lastInsideAt.map(milliseconds) ?? NSNull(),
            "activeId": activeId ?? NSNull(),
            "activeStartAt": activeStartAt.map(milliseconds) ?? NSNull(),
        ]
        if let anchor {
            state["anchorLat"] = anchor.coordinate.latitude
            state["anchorLng"] = anchor.coordinate.longitude
        }
        if let activeLocation {
            state["activeLat"] = activeLocation.coordinate.latitude
            state["activeLng"] = activeLocation.coordinate.longitude
            state["activeAccuracy"] = activeLocation.horizontalAccuracy
        }
        guard let data = try? JSONSerialization.data(withJSONObject: state) else { return }
        defaults.set(data, forKey: Keys.state)
    }

    private func clearState() {
        defaults.removeObject(forKey: Keys.state)
    }

    private func restoreState() {
        guard let data = defaults.data(forKey: Keys.state),
              let state = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return }
        if let lat = state["anchorLat"] as? Double,
           let lng = state["anchorLng"] as? Double,
           let since = state["anchorSince"] as? Int {
            anchor = CLLocation(latitude: lat, longitude: lng)
            anchorSince = Date(timeIntervalSince1970: TimeInterval(since) / 1000)
        }
        if let inside = state["lastInsideAt"] as? Int {
            lastInsideAt = Date(timeIntervalSince1970: TimeInterval(inside) / 1000)
        }
        activeId = state["activeId"] as? String
        if let start = state["activeStartAt"] as? Int {
            activeStartAt = Date(timeIntervalSince1970: TimeInterval(start) / 1000)
        }
        if let lat = state["activeLat"] as? Double,
           let lng = state["activeLng"] as? Double {
            activeLocation = CLLocation(latitude: lat, longitude: lng)
        }
    }

    // ── Helpers ──────────────────────────────────────────────────────────────

    private func emitStatus(_ tracking: Bool) {
        sink?(["type": "status", "tracking": tracking, "sessionId": sessionId])
    }

    private func emitError(_ message: String) {
        sink?(["type": "error", "message": message])
    }

    private func batteryLevel() -> Int {
        let level = UIDevice.current.batteryLevel
        if level < 0 { return 0 }
        return max(0, min(100, Int((level * 100).rounded())))
    }

    private func providerName(_ location: CLLocation) -> String {
        if #available(iOS 15.0, *) {
            if location.sourceInformation?.isSimulatedBySoftware == true {
                return "simulated"
            }
        }
        return "coreLocation"
    }

    private func milliseconds(_ date: Date) -> Int {
        Int(date.timeIntervalSince1970 * 1000)
    }
}
