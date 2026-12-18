import AVFoundation
import CloudKit
import Flutter
import LocalAuthentication
import PDFKit
import QuickLook
import QuickLookThumbnailing
import Security
import StoreKit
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
        PlusStore.shared.channel = channel
    PlusStore.shared.listenForUpdates()
    LinkRouter.shared.channel = channel
    // Links from widgets, Siri and the Share extension (com.sunillovesp.notes://…).
    registrar.addSceneDelegate(bridge)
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
    case "authInfo": authInfo(result)
    case "authenticate": authenticate(args, result)
    case "keychainGet": result(Keychain.get(args["key"] as? String ?? ""))
    case "keychainSet": result(Keychain.set(args["key"] as? String ?? "", args["value"] as? String ?? ""))
    case "keychainDelete": result(Keychain.delete(args["key"] as? String ?? ""))
    case "protectFile": protectFile(args, result)
    case "cloudStatus": CloudSync.shared.status(result)
    case "cloudFetch": CloudSync.shared.fetch(args, result)
    case "cloudSave": CloudSync.shared.save(args, result)
    case "setAppIcon": setAppIcon(args, result)
    case "currentAppIcon": result(UIApplication.shared.alternateIconName)
    case "storeProducts": PlusStore.shared.products(args, result)
    case "storePurchase": PlusStore.shared.purchase(args, result)
    case "storeEntitlements": PlusStore.shared.entitlements(result)
        case "storeRestore": PlusStore.shared.restore(result)
    default:
      if !handleSystemIntegration(call, result) { result(FlutterMethodNotImplemented) }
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

// MARK: - Face ID / Touch ID with device passcode fallback

extension NativeBridge {
  fileprivate func authInfo(_ result: @escaping FlutterResult) {
    let context = LAContext()
    var error: NSError?
    let canAuth = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    let biometry: String
    switch context.biometryType {
    case .faceID: biometry = "faceID"
    case .touchID: biometry = "touchID"
    default: biometry = "none"
    }
    var reason = "ok"
    if let code = (error as? LAError)?.code {
      reason = code == .passcodeNotSet ? "passcodeNotSet" : "unavailable"
    }
    result(["available": canAuth, "biometry": biometry, "reason": reason])
  }

  /// Face ID / Touch ID, falling back to the device passcode (.deviceOwnerAuthentication).
  fileprivate func authenticate(_ args: [String: Any], _ result: @escaping FlutterResult) {
    let context = LAContext()
    context.localizedCancelTitle = "Cancel"
    let reason = args["reason"] as? String ?? "Unlock Notes"
    context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, error in
      var code = ok ? "ok" : "failed"
      if let laCode = (error as? LAError)?.code {
        switch laCode {
        case .userCancel, .appCancel, .systemCancel: code = "cancel"
        case .passcodeNotSet: code = "passcodeNotSet"
        case .biometryLockout: code = "lockout"
        default: code = "failed"
        }
      }
      DispatchQueue.main.async { result(code) }
    }
  }

  /// Sets iOS Data Protection on a file or folder: "complete" (unreadable while the device is
  /// locked) or "untilFirstAuth" (readable after the first unlock since boot).
  fileprivate func protectFile(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let path = args["path"] as? String else {
      result(false)
      return
    }
    let level: FileProtectionType = (args["level"] as? String) == "untilFirstAuth"
      ? .completeUntilFirstUserAuthentication : .complete
    do {
      try FileManager.default.setAttributes([.protectionKey: level], ofItemAtPath: path)
      result(true)
    } catch {
      result(false)
    }
  }
}

// MARK: - Keychain (generic passwords, this device only, available while unlocked)

enum Keychain {
  private static let service = "notes.secure"

  private static func query(_ key: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: service,
     kSecAttrAccount as String: key]
  }

  static func get(_ key: String) -> String? {
    var q = query(key)
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  static func set(_ key: String, _ value: String) -> Bool {
    let data = Data(value.utf8)
    let update: [String: Any] = [
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    let status = SecItemUpdate(query(key) as CFDictionary, update as CFDictionary)
    if status == errSecItemNotFound {
      var add = query(key)
      add.merge(update) { $1 }
      return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
    return status == errSecSuccess
  }

  static func delete(_ key: String) -> Bool {
    let status = SecItemDelete(query(key) as CFDictionary)
    return status == errSecSuccess || status == errSecItemNotFound
  }
}

// MARK: - CloudKit transport
//
// Syncs records in a custom zone of the user's private database. Each record stores an
// entity as JSON plus an optional file asset. Conflict resolution happens in Dart; this layer
// only reports outcomes. CloudKit is used only when NotesCloudKitEnabled is true in Info.plist,
// which requires the iCloud (CloudKit) capability — a paid Apple Developer Program feature.

final class CloudSync {
  static let shared = CloudSync()
  private let zoneID = CKRecordZone.ID(zoneName: "Notes", ownerName: CKCurrentUserDefaultName)
  private var zoneReady = false

  private var enabled: Bool { (Bundle.main.object(forInfoDictionaryKey: "NotesCloudKitEnabled") as? Bool) ?? false }
  private var database: CKDatabase? {
    guard enabled else { return nil }
    let id = Bundle.main.object(forInfoDictionaryKey: "NotesCloudKitContainer") as? String ?? "iCloud.com.sunillovesp.notes"
    return CKContainer(identifier: id).privateCloudDatabase
  }

  func status(_ result: @escaping FlutterResult) {
    guard enabled else {
      result("notConfigured")
      return
    }
    let id = Bundle.main.object(forInfoDictionaryKey: "NotesCloudKitContainer") as? String ?? "iCloud.com.sunillovesp.notes"
    CKContainer(identifier: id).accountStatus { status, _ in
      let s: String
      switch status {
      case .available: s = "available"
      case .noAccount: s = "noAccount"
      case .restricted: s = "restricted"
      case .temporarilyUnavailable: s = "temporarilyUnavailable"
      default: s = "unknown"
      }
      DispatchQueue.main.async { result(s) }
    }
  }

  private func errorCode(_ error: Error) -> [String: Any] {
    guard let ck = error as? CKError else { return ["error": "failed"] }
    var code = "failed"
    switch ck.code {
    case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
      code = "retry"
    case .changeTokenExpired: code = "tokenExpired"
    case .zoneNotFound, .userDeletedZone: code = "zoneMissing"
    case .notAuthenticated: code = "noAccount"
    case .quotaExceeded: code = "quota"
    default: code = "failed"
    }
    return ["error": code, "retryAfter": ck.retryAfterSeconds ?? 0]
  }

  private func ensureZone(_ db: CKDatabase, _ done: @escaping (Error?) -> Void) {
    if zoneReady { return done(nil) }
    let op = CKModifyRecordZonesOperation(recordZonesToSave: [CKRecordZone(zoneID: zoneID)], recordZoneIDsToDelete: nil)
    op.modifyRecordZonesResultBlock = { r in
      if case .failure(let e) = r { return done(e) }
      self.zoneReady = true
      done(nil)
    }
    db.add(op)
  }

  private func systemFields(_ record: CKRecord) -> String {
    let coder = NSKeyedArchiver(requiringSecureCoding: true)
    record.encodeSystemFields(with: coder)
    coder.finishEncoding()
    return coder.encodedData.base64EncodedString()
  }

  private func encode(_ record: CKRecord) -> [String: Any] {
    var out: [String: Any] = [
      "name": record.recordID.recordName,
      "json": record["json"] as? String ?? "",
      "modified": ((record["modifiedAt"] as? Date) ?? record.modificationDate ?? Date()).timeIntervalSince1970 * 1000,
            "sys": systemFields(record),
      "tag": record.recordChangeTag ?? "",
    ]
    if let asset = record["asset"] as? CKAsset, let url = asset.fileURL {
      let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      if (try? FileManager.default.copyItem(at: url, to: copy)) != nil { out["assetPath"] = copy.path }
    }
    return out
  }

  func fetch(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let db = database else { return result(["error": "notConfigured"]) }
    ensureZone(db) { err in
      if let err = err { return DispatchQueue.main.async { result(self.errorCode(err)) } }
      let config = CKFetchRecordZoneChangesOperation.ZoneConfiguration()
      if let b64 = args["token"] as? String, let data = Data(base64Encoded: b64) {
        config.previousServerChangeToken = try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
      }
      let op = CKFetchRecordZoneChangesOperation(recordZoneIDs: [self.zoneID], configurationsByRecordZoneID: [self.zoneID: config])
      var records: [[String: Any]] = []
      var deleted: [String] = []
      var token: CKServerChangeToken?
      op.recordWasChangedBlock = { _, r in if case .success(let rec) = r { records.append(self.encode(rec)) } }
      op.recordWithIDWasDeletedBlock = { id, _ in deleted.append(id.recordName) }
      op.recordZoneChangeTokensUpdatedBlock = { _, t, _ in token = t }
      op.recordZoneFetchResultBlock = { _, r in if case .success(let z) = r { token = z.serverChangeToken } }
      op.fetchRecordZoneChangesResultBlock = { r in
        DispatchQueue.main.async {
          if case .failure(let e) = r { return result(self.errorCode(e)) }
          var out: [String: Any] = ["records": records, "deleted": deleted]
          if let t = token, let data = try? NSKeyedArchiver.archivedData(withRootObject: t, requiringSecureCoding: true) {
            out["token"] = data.base64EncodedString()
          }
          result(out)
        }
      }
      db.add(op)
    }
  }

  func save(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let db = database else { return result(["error": "notConfigured"]) }
    let items = args["records"] as? [[String: Any]] ?? []
    let deletes = (args["deletes"] as? [String] ?? []).map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
    ensureZone(db) { err in
      if let err = err { return DispatchQueue.main.async { result(self.errorCode(err)) } }
      var toSave: [CKRecord] = []
      for item in items {
        guard let name = item["name"] as? String, let type = item["type"] as? String else { continue }
        var record: CKRecord?
        if let sys = item["sys"] as? String, let data = Data(base64Encoded: sys),
           let coder = try? NSKeyedUnarchiver(forReadingFrom: data) {
          coder.requiresSecureCoding = true
          record = CKRecord(coder: coder)
          coder.finishDecoding()
        }
        let rec = record ?? CKRecord(recordType: type, recordID: CKRecord.ID(recordName: name, zoneID: self.zoneID))
        rec["json"] = item["json"] as? String
        rec["modifiedAt"] = Date(timeIntervalSince1970: (item["modified"] as? Double ?? 0) / 1000)
        if let path = item["assetPath"] as? String { rec["asset"] = CKAsset(fileURL: URL(fileURLWithPath: path)) }
        toSave.append(rec)
      }
      let op = CKModifyRecordsOperation(recordsToSave: toSave, recordIDsToDelete: deletes)
      op.savePolicy = .ifServerRecordUnchanged
      op.isAtomic = false
            var saved: [String: [String: String]] = [:]
      var conflicts: [[String: Any]] = []
      var failed: [String: Any] = [:]
      op.perRecordSaveBlock = { id, r in
        switch r {
                case .success(let rec): saved[id.recordName] = ["sys": self.systemFields(rec), "tag": rec.recordChangeTag ?? ""]
        case .failure(let e):
          if let ck = e as? CKError, ck.code == .serverRecordChanged, let server = ck.serverRecord {
            conflicts.append(self.encode(server))
          } else {
            failed[id.recordName] = self.errorCode(e)["error"]
          }
        }
      }
      op.perRecordDeleteBlock = { id, r in
        if case .failure(let e) = r, (e as? CKError)?.code != .unknownItem { failed[id.recordName] = self.errorCode(e)["error"] }
      }
      op.modifyRecordsResultBlock = { r in
        DispatchQueue.main.async {
          if case .failure(let e) = r, saved.isEmpty, conflicts.isEmpty, failed.isEmpty { return result(self.errorCode(e)) }
          result(["saved": saved, "conflicts": conflicts, "failed": failed])
        }
      }
      db.add(op)
    }
  }
}

// MARK: - Alternate app icons

extension NativeBridge {
  fileprivate func setAppIcon(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard UIApplication.shared.supportsAlternateIcons else { return result(false) }
    let name = args["name"] as? String  // nil = the default icon
    UIApplication.shared.setAlternateIconName(name) { error in
      DispatchQueue.main.async { result(error == nil) }
    }
  }
}

// MARK: - StoreKit 2 (Notes Plus)
//
// Products are configured in App Store Connect (or Notes.storekit for local testing from Xcode).
// Entitlements come from Transaction.currentEntitlements, verified by StoreKit.

final class PlusStore {
  static let shared = PlusStore()
  var channel: FlutterMethodChannel?
  private var updates: Task<Void, Never>?
  private var cache: [String: Product] = [:]

  /// Purchases made elsewhere (Ask to Buy approvals, other devices, refunds) arrive here.
  func listenForUpdates() {
    updates = Task.detached {
      for await update in Transaction.updates {
        if case .verified(let t) = update { await t.finish() }
        await MainActor.run { self.channel?.invokeMethod("entitlementsChanged", arguments: nil) }
      }
    }
  }

  func products(_ args: [String: Any], _ result: @escaping FlutterResult) {
    let ids = args["ids"] as? [String] ?? []
    Task {
      do {
        let list = try await Product.products(for: ids)
        var out: [[String: Any]] = []
        for p in list {
          cache[p.id] = p
          var item: [String: Any] = ["id": p.id, "title": p.displayName, "price": p.displayPrice, "description": p.description]
          if let sub = p.subscription {
            item["period"] = sub.subscriptionPeriod.unit == .year ? "year" : (sub.subscriptionPeriod.unit == .month ? "month" : "week")
            if let intro = sub.introductoryOffer, intro.paymentMode == .freeTrial {
              let n = intro.period.value
              let unit = intro.period.unit == .week ? "week" : (intro.period.unit == .day ? "day" : "month")
              item["trial"] = "\(n) \(unit)\(n == 1 ? "" : "s")"
            }
          } else {
            item["period"] = "lifetime"
          }
          out.append(item)
        }
        await MainActor.run { result(out) }
      } catch {
        await MainActor.run { result(FlutterError(code: "unavailable", message: nil, details: nil)) }
      }
    }
  }

  func purchase(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let id = args["id"] as? String else { return result("failed") }
    Task {
      do {
        let product: Product
        if let p = cache[id] { product = p } else if let p = try await Product.products(for: [id]).first { product = p } else {
          return await MainActor.run { result("failed") }
        }
        let outcome = try await product.purchase()
        var status = "failed"
        switch outcome {
        case .success(let verification):
          if case .verified(let t) = verification {
            await t.finish()
            status = "purchased"
          }
        case .userCancelled: status = "cancelled"
        case .pending: status = "pending"
        @unknown default: status = "failed"
        }
        await MainActor.run { result(status) }
      } catch {
        await MainActor.run { result("failed") }
      }
    }
  }

  private func currentEntitlements() async -> [[String: Any]] {
    var out: [[String: Any]] = []
    for await r in Transaction.currentEntitlements {
      guard case .verified(let t) = r, t.revocationDate == nil else { continue }
      var item: [String: Any] = ["id": t.productID]
      if let exp = t.expirationDate { item["expires"] = exp.timeIntervalSince1970 * 1000 }
      out.append(item)
    }
    return out
  }

  func entitlements(_ result: @escaping FlutterResult) {
    Task {
      let list = await currentEntitlements()
      await MainActor.run { result(list) }
    }
  }

  func restore(_ result: @escaping FlutterResult) {
    Task {
      try? await AppStore.sync()
      let list = await currentEntitlements()
      await MainActor.run { result(list) }
    }
  }
}
