import Foundation

/// The App Group container shared by the app, its widgets, the Share extension and Siri/Shortcuts.
///
///   widgets/snapshot.json   written by the app: what widgets and Siri may show
///   inbox/*.json            written by the extensions and intents: notes, tasks and task
///                           check-offs for the app to import the next time it runs
///   inbox/files/            attachments that came with inbox items
///
/// Only the app changes the workspace itself; everything else goes through the inbox, so there's
/// a single writer and nothing is lost if the app isn't running.
enum SharedContainer {
  static let groupID = "group.com.sunillovesp.notes"
  static let urlScheme = "com.sunillovesp.notes"

  static var root: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
  }

  static var inbox: URL? { root?.appendingPathComponent("inbox", isDirectory: true) }
  static var snapshotURL: URL? { root?.appendingPathComponent("widgets/snapshot.json") }

  /// A link into the app, e.g. `link("note/abc")`.
  static func link(_ path: String) -> URL {
    URL(string: "\(urlScheme)://\(path)")!
  }

  // MARK: Inbox

  enum InboxError: Error { case unavailable }

  /// Queues an item for the app. Written atomically, so the app never sees half an item.
  static func enqueue(_ item: [String: Any]) throws {
    guard let inbox else { throw InboxError.unavailable }
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
    var item = item
    item["created"] = Int(Date().timeIntervalSince1970 * 1000)
    let data = try JSONSerialization.data(withJSONObject: item)
    let name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString).json"
    try data.write(to: inbox.appendingPathComponent(name), options: .atomic)
  }

  /// Copies a file into the inbox and returns its path relative to the inbox. Copying streams
  /// from disk, so large videos and PDFs are fine.
  static func addFile(from url: URL, name: String) throws -> String {
    guard let inbox else { throw InboxError.unavailable }
    let files = inbox.appendingPathComponent("files", isDirectory: true)
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
    let safe = name.replacingOccurrences(of: "/", with: "-")
    let relative = "files/\(UUID().uuidString)-\(safe)"
    try FileManager.default.copyItem(at: url, to: inbox.appendingPathComponent(relative))
    return relative
  }

  static func addFile(data: Data, name: String) throws -> String {
    guard let inbox else { throw InboxError.unavailable }
    let files = inbox.appendingPathComponent("files", isDirectory: true)
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
    let relative = "files/\(UUID().uuidString)-\(name.replacingOccurrences(of: "/", with: "-"))"
    try data.write(to: inbox.appendingPathComponent(relative), options: .atomic)
    return relative
  }

  // MARK: Snapshot

  static func readSnapshot() -> WidgetSnapshot? {
    guard let url = snapshotURL, let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
  }

  static func writeSnapshot(_ snapshot: WidgetSnapshot) {
    guard let url = snapshotURL, let data = try? JSONEncoder().encode(snapshot) else { return }
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: url, options: .atomic)
  }
}

/// What the app publishes for widgets and Siri. Written by the Dart side (see
/// lib/services/system_integration.dart); field names must match.
struct WidgetSnapshot: Codable {
  /// Milliseconds since 1970.
  var generated: Double
  /// App Lock is on: widgets show no note or task content.
  var appLocked: Bool
  /// The user turned off content in widgets.
  var hideContent: Bool
  var notes: [Note]
  /// Open tasks due in the next week or overdue, plus tasks completed today. Widgets decide
  /// what's "today" themselves, so they stay right after midnight.
  var tasks: [Task]
  /// Every unlocked note's id and title, for finding notes from Siri and Shortcuts.
  var titles: [Title]

  struct Note: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var preview: String
    var emoji: String?
    var updated: Double
  }

  struct Task: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var due: Double?
    var priority: Int
    var done: Bool
  }

  struct Title: Codable, Hashable {
    var id: String
    var title: String
  }

  var showsContent: Bool { !appLocked && !hideContent }
}
