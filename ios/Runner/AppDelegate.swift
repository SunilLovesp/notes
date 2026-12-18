import AVFoundation
import Flutter
import PDFKit
import QuickLook
import QuickLookThumbnailing
import UIKit
import UserNotifications
import VisionKit
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Lets reminders appear while the app is open (flutter_local_notifications).
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // Lets notification actions (Snooze, Mark as Done) run plugins in a background isolate.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "NativeBridge") {
      NativeBridge.register(with: registrar)
    }
  }
}

// MARK: - Native features used by the app (channel "notes/native")
//
// scanDocument   VisionKit document camera → multi-page PDF
// previewFile    Quick Look preview for any attachment
// thumbnail      Quick Look thumbnail (first page of PDFs, documents, images)
// share          System share sheet for files and text
// startRecording / recordingStatus / stopRecording / cancelRecording   AVAudioRecorder

final class NativeBridge: NSObject, FlutterPlugin {
  private static var instance: NativeBridge?
  private var pendingScan: FlutterResult?
  private var previewItems: [PreviewItem] = []
  private var recorder: AVAudioRecorder?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "notes/native", binaryMessenger: registrar.messenger())
    let bridge = NativeBridge()
    instance = bridge
    registrar.addMethodCallDelegate(bridge, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "scanDocument": scanDocument(result)
    case "previewFile": previewFile(args, result)
    case "thumbnail": thumbnail(args, result)
    case "share": share(args, result)
    case "startRecording": startRecording(args, result)
    case "recordingStatus": recordingStatus(result)
    case "stopRecording": stopRecording(result)
    case "cancelRecording": cancelRecording(result)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    var vc = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let presented = vc?.presentedViewController { vc = presented }
    return vc
  }

  // MARK: Document scanning

  private func scanDocument(_ result: @escaping FlutterResult) {
    guard VNDocumentCameraViewController.isSupported else {
      result(FlutterError(code: "unsupported", message: "Document scanning isn't available on this device.", details: nil))
      return
    }
    guard let top = NativeBridge.topViewController() else {
      result(FlutterError(code: "no_view", message: "No view to present from.", details: nil))
      return
    }
    pendingScan = result
    let scanner = VNDocumentCameraViewController()
    scanner.delegate = self
    top.present(scanner, animated: true)
  }

  // MARK: Quick Look

  private func previewFile(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let path = args["path"] as? String, let top = NativeBridge.topViewController() else {
      result(false)
      return
    }
    previewItems = [PreviewItem(url: URL(fileURLWithPath: path), title: args["title"] as? String)]
    let controller = QLPreviewController()
    controller.dataSource = self
    top.present(controller, animated: true)
    result(true)
  }

  private func thumbnail(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let path = args["path"] as? String, let out = args["out"] as? String else {
      result(nil)
      return
    }
    let size = CGSize(width: args["width"] as? Double ?? 300, height: args["height"] as? Double ?? 400)
    let request = QLThumbnailGenerator.Request(
      fileAt: URL(fileURLWithPath: path), size: size, scale: UIScreen.main.scale, representationTypes: .thumbnail)
    QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
      var written: String?
      if let data = rep?.uiImage.pngData(), (try? data.write(to: URL(fileURLWithPath: out))) != nil {
        written = out
      }
      DispatchQueue.main.async { result(written) }
    }
  }

  // MARK: Sharing

  private func share(_ args: [String: Any], _ result: @escaping FlutterResult) {
    var items: [Any] = (args["paths"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }
    if let text = args["text"] as? String, !text.isEmpty { items.append(text) }
    guard !items.isEmpty, let top = NativeBridge.topViewController() else {
      result(false)
      return
    }
    let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
    if let pop = controller.popoverPresentationController {
      pop.sourceView = top.view
      pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
      pop.permittedArrowDirections = []
    }
    controller.completionWithItemsHandler = { _, completed, _, _ in result(completed) }
    top.present(controller, animated: true)
  }

  // MARK: Audio recording

  private func startRecording(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let path = args["path"] as? String else {
      result(false)
      return
    }
    let begin = { (granted: Bool) in
      DispatchQueue.main.async {
        guard granted else {
          result(FlutterError(code: "denied", message: "Microphone access is off.", details: nil))
          return
        }
        do {
          let session = AVAudioSession.sharedInstance()
          try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
          try session.setActive(true)
          let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
          ]
          let rec = try AVAudioRecorder(url: URL(fileURLWithPath: path), settings: settings)
          rec.isMeteringEnabled = true
          rec.record()
          self.recorder = rec
          result(true)
        } catch {
          result(FlutterError(code: "failed", message: error.localizedDescription, details: nil))
        }
      }
    }
    if #available(iOS 17.0, *) {
      AVAudioApplication.requestRecordPermission(completionHandler: begin)
    } else {
      AVAudioSession.sharedInstance().requestRecordPermission(begin)
    }
  }

  private func recordingStatus(_ result: @escaping FlutterResult) {
    guard let rec = recorder else {
      result(nil)
      return
    }
    rec.updateMeters()
    let power = rec.averagePower(forChannel: 0)  // -160…0 dB
    let level = max(0, min(1, (Double(power) + 50) / 50))
    result(["seconds": rec.currentTime, "level": level])
  }

  private func stopRecording(_ result: @escaping FlutterResult) {
    guard let rec = recorder else {
      result(nil)
      return
    }
    let seconds = rec.currentTime
    rec.stop()
    recorder = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    result(seconds)
  }

  private func cancelRecording(_ result: @escaping FlutterResult) {
    recorder?.stop()
    recorder?.deleteRecording()
    recorder = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    result(true)
  }
}

extension NativeBridge: VNDocumentCameraViewControllerDelegate {
  func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
    let pdf = PDFDocument()
    for i in 0..<scan.pageCount {
      if let page = PDFPage(image: scan.imageOfPage(at: i)) { pdf.insert(page, at: pdf.pageCount) }
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("Scan-\(Int(Date().timeIntervalSince1970)).pdf")
    let ok = pdf.write(to: url)
    controller.dismiss(animated: true)
    pendingScan?(ok ? ["path": url.path, "pages": scan.pageCount] : nil)
    pendingScan = nil
  }

  func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
    controller.dismiss(animated: true)
    pendingScan?(nil)
    pendingScan = nil
  }

  func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
    controller.dismiss(animated: true)
    pendingScan?(FlutterError(code: "failed", message: error.localizedDescription, details: nil))
    pendingScan = nil
  }
}

extension NativeBridge: QLPreviewControllerDataSource {
  func numberOfPreviewItems(in controller: QLPreviewController) -> Int { previewItems.count }

  func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
    previewItems[index]
  }
}

/// A file shown in Quick Look with a friendly title instead of its stored file name.
final class PreviewItem: NSObject, QLPreviewItem {
  let previewItemURL: URL?
  let previewItemTitle: String?

  init(url: URL, title: String?) {
    previewItemURL = url
    previewItemTitle = title
  }
}
