import AppIntents
import Flutter
import UIKit
import WidgetKit

// Widgets, the Share extension, Siri and Shortcuts talk to the app through links
// (com.sunillovesp.notes://…) and the shared App Group inbox (see Shared/SharedContainer.swift).

/// Delivers links to the Flutter side, holding them until it's ready (cold launches).
final class LinkRouter {
  static let shared = LinkRouter()
  var channel: FlutterMethodChannel?
  private var dartReady = false
  private var pending: [String] = []

  /// Returns false for links that aren't ours.
  @discardableResult
  func handle(_ url: URL) -> Bool {
    guard url.scheme == SharedContainer.urlScheme else { return false }
    if dartReady, let channel {
      channel.invokeMethod("openLink", arguments: url.absoluteString)
    } else {
      pending.append(url.absoluteString)
    }
    return true
  }

  /// Something was added to the inbox while the app is running (e.g. a Siri request).
  func inboxChanged() {
    if dartReady { channel?.invokeMethod("inboxChanged", arguments: nil) }
  }

  /// Called by Dart once it can handle links; returns any that arrived before.
  func ready() -> [String] {
    dartReady = true
    defer { pending = [] }
    return pending
  }
}

extension NativeBridge: FlutterSceneLifeCycleDelegate {
  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
    for context in connectionOptions?.urlContexts ?? [] {
      LinkRouter.shared.handle(context.url)
    }
    return false
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    var handled = false
    for context in URLContexts where LinkRouter.shared.handle(context.url) {
      handled = true
    }
    return handled
  }

  func handleSystemIntegration(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) -> Bool {
    switch call.method {
    case "appGroupPath":
      result(SharedContainer.root?.path)
    case "reloadWidgets":
      WidgetCenter.shared.reloadAllTimelines()
      result(nil)
    case "linksReady":
      result(LinkRouter.shared.ready())
    default:
      return false
    }
    return true
  }
}

// MARK: - Siri and Shortcuts

@available(iOS 17.0, *)
struct NewNoteIntent: AppIntent {
  static var title: LocalizedStringResource = "New Note"
  static var description = IntentDescription("Saves a new note with the text you give it.")
  static var openAppWhenRun = false

  @Parameter(title: "Text", requestValueDialog: "What do you want to note down?")
  var text: String

  @Parameter(title: "Title")
  var noteTitle: String?

  func perform() async throws -> some IntentResult & ProvidesDialog {
    try SharedContainer.enqueue(["kind": "note", "title": noteTitle ?? "", "text": text, "files": [] as [Any]])
    await MainActor.run { LinkRouter.shared.inboxChanged() }
    return .result(dialog: "Saved to your notes.")
  }
}

@available(iOS 17.0, *)
struct AddTaskIntent: AppIntent {
  static var title: LocalizedStringResource = "Add Task"
  static var description = IntentDescription("Adds a task, optionally with a due date.")
  static var openAppWhenRun = false

  @Parameter(title: "Task", requestValueDialog: "What's the task?")
  var taskTitle: String

  @Parameter(title: "Due")
  var due: Date?

  func perform() async throws -> some IntentResult & ProvidesDialog {
    var item: [String: Any] = ["kind": "task", "title": taskTitle]
    if let due { item["due"] = Int(due.timeIntervalSince1970 * 1000) }
    try SharedContainer.enqueue(item)
    await MainActor.run { LinkRouter.shared.inboxChanged() }
    return .result(dialog: "Added “\(taskTitle)” to your tasks.")
  }
}

@available(iOS 17.0, *)
struct SearchNotesIntent: AppIntent {
  static var title: LocalizedStringResource = "Search Notes"
  static var description = IntentDescription("Opens Notes and searches your notes and tasks.")
  static var openAppWhenRun = true

  @Parameter(title: "Search for", requestValueDialog: "What are you looking for?")
  var query: String

  @MainActor
  func perform() async throws -> some IntentResult {
    var c = URLComponents(string: SharedContainer.link("search").absoluteString)!
    c.queryItems = [URLQueryItem(name: "q", value: query)]
    LinkRouter.shared.handle(c.url!)
    return .result()
  }
}

@available(iOS 17.0, *)
struct ShowTasksIntent: AppIntent {
  static var title: LocalizedStringResource = "Show Today's Tasks"
  static var description = IntentDescription("Opens Notes on today's tasks.")
  static var openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    LinkRouter.shared.handle(SharedContainer.link("tasks"))
    return .result()
  }
}

@available(iOS 17.0, *)
struct OpenNoteIntent: AppIntent {
  static var title: LocalizedStringResource = "Open Note"
  static var description = IntentDescription("Opens one of your notes.")
  static var openAppWhenRun = true

  @Parameter(title: "Note")
  var note: NoteEntity

  @MainActor
  func perform() async throws -> some IntentResult {
    LinkRouter.shared.handle(SharedContainer.link("note/\(note.id)"))
    return .result()
  }
}

/// A note as Siri and Shortcuts see it: just its title. Locked notes aren't listed, and with
/// App Lock on none are.
@available(iOS 17.0, *)
struct NoteEntity: AppEntity {
  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Note"
  static var defaultQuery = NoteQuery()

  var id: String
  var title: String

  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

@available(iOS 17.0, *)
struct NoteQuery: EntityStringQuery {
  private var titles: [WidgetSnapshot.Title] {
    guard let s = SharedContainer.readSnapshot(), s.showsContent else { return [] }
    return s.titles
  }

  func entities(for identifiers: [String]) async throws -> [NoteEntity] {
    titles.filter { identifiers.contains($0.id) }.map { NoteEntity(id: $0.id, title: $0.title) }
  }

  func entities(matching string: String) async throws -> [NoteEntity] {
    titles.filter { $0.title.localizedCaseInsensitiveContains(string) }.prefix(50).map { NoteEntity(id: $0.id, title: $0.title) }
  }

  func suggestedEntities() async throws -> [NoteEntity] {
    titles.prefix(20).map { NoteEntity(id: $0.id, title: $0.title) }
  }
}

@available(iOS 17.0, *)
struct NotesShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: NewNoteIntent(),
      phrases: ["New note in \(.applicationName)", "Take a note in \(.applicationName)", "Create a \(.applicationName) note"],
      shortTitle: "New Note",
      systemImageName: "square.and.pencil")
    AppShortcut(
      intent: AddTaskIntent(),
      phrases: ["Add a task in \(.applicationName)", "New task in \(.applicationName)"],
      shortTitle: "Add Task",
      systemImageName: "checkmark.circle")
    AppShortcut(
      intent: SearchNotesIntent(),
      phrases: ["Search \(.applicationName)", "Search my notes in \(.applicationName)"],
      shortTitle: "Search Notes",
      systemImageName: "magnifyingglass")
    AppShortcut(
      intent: ShowTasksIntent(),
      phrases: ["Show my tasks in \(.applicationName)", "What's due today in \(.applicationName)"],
      shortTitle: "Today's Tasks",
      systemImageName: "list.bullet")
    AppShortcut(
      intent: OpenNoteIntent(),
      phrases: ["Open \(\.$note) in \(.applicationName)"],
      shortTitle: "Open Note",
      systemImageName: "doc.text")
  }
}
