import AVFoundation
import Flutter
import GoogleMaps
import Speech
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var trackingManager: LocationTrackingManager?
  private var speechManager: SpeechRecognitionManager?
  private var pdfDownloadManager: PdfDownloadManager?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let mapsKey = Bundle.main.object(forInfoDictionaryKey: "GMSApiKey") as? String,
       !mapsKey.isEmpty,
       !mapsKey.hasPrefix("$(") {
      GMSServices.provideAPIKey(mapsKey)
    } else {
      NSLog("⚠️ Google Maps API key missing. Set GOOGLE_MAPS_API_KEY in ios/Flutter/Secrets.xcconfig (from .env).")
    }
    GeneratedPluginRegistrant.register(with: self)
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    // Under UIScene, window/rootViewController may not be ready yet — retry from become-active.
    setupTrackingChannelIfNeeded()
    return launched
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    setupTrackingChannelIfNeeded()
    super.applicationDidBecomeActive(application)
  }

  /// Sets up the native tracking bridge once the Flutter engine messenger is available.
  /// Prefer plugin registrar; fall back to any connected FlutterViewController (scene window).
  private func setupTrackingChannelIfNeeded() {
    if trackingManager == nil {
      if let registrar = registrar(forPlugin: "PropCareTracking") {
        trackingManager = LocationTrackingManager(messenger: registrar.messenger())
      } else if let messenger = flutterMessengerFromConnectedScenes() {
        trackingManager = LocationTrackingManager(messenger: messenger)
      } else if let controller = window?.rootViewController as? FlutterViewController {
        trackingManager = LocationTrackingManager(messenger: controller.binaryMessenger)
      }
    }

    if speechManager == nil {
      if let registrar = registrar(forPlugin: "PropCareSpeech") {
        speechManager = SpeechRecognitionManager(messenger: registrar.messenger())
      } else if let messenger = flutterMessengerFromConnectedScenes() {
        speechManager = SpeechRecognitionManager(messenger: messenger)
      } else if let controller = window?.rootViewController as? FlutterViewController {
        speechManager = SpeechRecognitionManager(messenger: controller.binaryMessenger)
      }
    }

    if pdfDownloadManager == nil {
      if let registrar = registrar(forPlugin: "PropCarePdf") {
        pdfDownloadManager = PdfDownloadManager(messenger: registrar.messenger())
      } else if let messenger = flutterMessengerFromConnectedScenes() {
        pdfDownloadManager = PdfDownloadManager(messenger: messenger)
      } else if let controller = window?.rootViewController as? FlutterViewController {
        pdfDownloadManager = PdfDownloadManager(messenger: controller.binaryMessenger)
      }
    }
  }

  private func flutterMessengerFromConnectedScenes() -> FlutterBinaryMessenger? {
    for scene in UIApplication.shared.connectedScenes {
      guard let windowScene = scene as? UIWindowScene else { continue }
      for window in windowScene.windows {
        if let controller = window.rootViewController as? FlutterViewController {
          return controller.binaryMessenger
        }
      }
    }
    return nil
  }
}

final class SpeechRecognitionManager: NSObject {
  private let channel: FlutterMethodChannel
  private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
  private let audioEngine = AVAudioEngine()
  private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
  private var recognitionTask: SFSpeechRecognitionTask?

  init(messenger: FlutterBinaryMessenger) {
    self.channel = FlutterMethodChannel(name: "propcare/speech", binaryMessenger: messenger)
    super.init()
    self.channel.setMethodCallHandler { [weak self] call, result in
      self?.handleMethodCall(call, result: result)
    }
  }

  private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startListening":
      startListening(result: result)
    case "stopListening":
      stopAudioSession()
      DispatchQueue.main.async {
        self.channel.invokeMethod("onDone", arguments: nil)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startListening(result: @escaping FlutterResult) {
    SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
      guard let self = self else { return }
      guard authStatus == .authorized else {
        DispatchQueue.main.async {
          result(FlutterError(code: "PERMISSION_DENIED", message: "Speech recognition permission denied.", details: nil))
        }
        return
      }
      AVAudioSession.sharedInstance().requestRecordPermission { granted in
        guard granted else {
          DispatchQueue.main.async {
            result(FlutterError(code: "PERMISSION_DENIED", message: "Microphone permission denied.", details: nil))
          }
          return
        }
        DispatchQueue.main.async {
          self.beginRecognition(result: result)
        }
      }
    }
  }

  private func beginRecognition(result: @escaping FlutterResult) {
    stopAudioSession()
    guard let recognizer = speechRecognizer, recognizer.isAvailable else {
      result(FlutterError(code: "UNAVAILABLE", message: "Speech recognition is currently unavailable.", details: nil))
      return
    }

    do {
      let audioSession = AVAudioSession.sharedInstance()
      try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
      try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

      let request = SFSpeechAudioBufferRecognitionRequest()
      request.shouldReportPartialResults = true
      recognitionRequest = request

      let inputNode = audioEngine.inputNode
      let recordingFormat = inputNode.outputFormat(forBus: 0)
      inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
        request.append(buffer)
      }

      audioEngine.prepare()
      try audioEngine.start()

      recognitionTask = recognizer.recognitionTask(with: request) { [weak self] speechResult, error in
        guard let self = self else { return }
        if let res = speechResult {
          let text = res.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
          if res.isFinal {
            self.stopAudioSession()
            if !text.isEmpty {
              self.channel.invokeMethod("onFinalResult", arguments: text)
            } else {
              self.channel.invokeMethod("onDone", arguments: nil)
            }
          } else if !text.isEmpty {
            self.channel.invokeMethod("onPartialResult", arguments: text)
          }
        }
        if let err = error {
          self.stopAudioSession()
          self.channel.invokeMethod("onError", arguments: err.localizedDescription)
        }
      }

      result(true)
    } catch {
      stopAudioSession()
      result(FlutterError(code: "SPEECH_ERROR", message: error.localizedDescription, details: nil))
    }
  }

  private func stopAudioSession() {
    if audioEngine.isRunning {
      audioEngine.stop()
      audioEngine.inputNode.removeTap(onBus: 0)
    }
    recognitionRequest?.endAudio()
    recognitionRequest = nil
    recognitionTask?.cancel()
    recognitionTask = nil
  }
}

final class PdfDownloadManager: NSObject, UNUserNotificationCenterDelegate, UIDocumentInteractionControllerDelegate {
  private let channel: FlutterMethodChannel
  private var docController: UIDocumentInteractionController?

  init(messenger: FlutterBinaryMessenger) {
    self.channel = FlutterMethodChannel(name: "propcare/pdf", binaryMessenger: messenger)
    super.init()
    UNUserNotificationCenter.current().delegate = self
    self.channel.setMethodCallHandler { [weak self] call, result in
      self?.handleMethodCall(call, result: result)
    }
  }

  private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "saveAndNotifyPdf":
      guard let bytesData = args?["bytes"] as? FlutterStandardTypedData else {
        result(FlutterError(code: "INVALID_ARGS", message: "PDF bytes required", details: nil))
        return
      }
      let rawName = (args?["fileName"] as? String) ?? "training_report.pdf"
      saveAndNotify(fileName: rawName, data: bytesData.data, result: result)
    case "openPdf":
      let path = (args?["filePath"] as? String) ?? ""
      DispatchQueue.main.async {
        self.presentPdf(path: path)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func saveAndNotify(fileName: String, data: Data, result: @escaping FlutterResult) {
    let sanitized = fileName.replacingOccurrences(of: "[^a-zA-Z0-9._-]", with: "_", options: .regularExpression)
    let finalName = sanitized.lowercased().hasSuffix(".pdf") ? sanitized : "\(sanitized).pdf"

    guard let docsUrl = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
      result(FlutterError(code: "IO_ERROR", message: "Documents directory unavailable", details: nil))
      return
    }
    let fileUrl = docsUrl.appendingPathComponent(finalName)
    do {
      try data.write(to: fileUrl, options: .atomic)
    } catch {
      result(FlutterError(code: "WRITE_ERROR", message: error.localizedDescription, details: nil))
      return
    }

    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
      guard granted else { return }
      let content = UNMutableNotificationContent()
      content.title = "Training Report Downloaded"
      content.body = "Tap to open \(finalName)"
      content.sound = .default
      content.userInfo = ["pdfPath": fileUrl.path]

      let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.4, repeats: false)
      let req = UNNotificationRequest(
        identifier: "pdf_\(UUID().uuidString)",
        content: content,
        trigger: trigger
      )
      center.add(req, withCompletionHandler: nil)
    }

    result([
      "fileName": finalName,
      "filePath": fileUrl.path,
    ])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound])
    } else {
      completionHandler([.alert, .sound])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if let path = response.notification.request.content.userInfo["pdfPath"] as? String {
      DispatchQueue.main.async {
        self.presentPdf(path: path)
      }
    }
    completionHandler()
  }

  private func presentPdf(path: String) {
    guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return }
    let url = URL(fileURLWithPath: path)
    let controller = UIDocumentInteractionController(url: url)
    controller.delegate = self
    docController = controller
    if !controller.presentPreview(animated: true) {
      if let top = topViewController() {
        controller.presentOpenInMenu(from: top.view.bounds, in: top.view, animated: true)
      }
    }
  }

  func documentInteractionControllerViewControllerForPreview(_ controller: UIDocumentInteractionController) -> UIViewController {
    return topViewController() ?? UIViewController()
  }

  private func topViewController() -> UIViewController? {
    for scene in UIApplication.shared.connectedScenes {
      guard let windowScene = scene as? UIWindowScene else { continue }
      for window in windowScene.windows where window.isKeyWindow {
        var top = window.rootViewController
        while let presented = top?.presentedViewController {
          top = presented
        }
        return top
      }
    }
    return nil
  }
}
