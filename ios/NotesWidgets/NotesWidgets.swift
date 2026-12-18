import AppIntents
import SwiftUI
import WidgetKit

// Home Screen and Lock Screen widgets. They read the snapshot the app publishes in the shared
// App Group container and never see locked notes. With App Lock on, they show no content.

@main
struct NotesWidgetBundle: WidgetBundle {
  var body: some Widget {
    QuickNoteWidget()
    RecentNotesWidget()
    TasksWidget()
  }
}

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
  let date: Date
  let snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
  func placeholder(in context: Context) -> SnapshotEntry {
    SnapshotEntry(date: .now, snapshot: .sample)
  }

  func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
    let snap = SharedContainer.readSnapshot()
    completion(SnapshotEntry(date: .now, snapshot: context.isPreview ? (snap ?? .sample) : snap))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
    // The app asks WidgetKit to reload whenever its data changes; the midnight refresh moves
    // tomorrow's tasks into "today".
    let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
    completion(Timeline(entries: [SnapshotEntry(date: .now, snapshot: SharedContainer.readSnapshot())], policy: .after(midnight)))
  }
}

extension WidgetSnapshot {
  static let sample = WidgetSnapshot(
    generated: Date().timeIntervalSince1970 * 1000, appLocked: false, hideContent: false,
    notes: [
      .init(id: "1", title: "Weekly review", preview: "Wins, lessons and next week's focus", emoji: "🗓️", updated: 0),
      .init(id: "2", title: "Trip ideas", preview: "Coast road, two nights", emoji: "🧭", updated: 0),
      .init(id: "3", title: "Reading list", preview: "Three books for spring", emoji: "📚", updated: 0),
    ],
    tasks: [
      .init(id: "a", title: "Plan the week", due: Date().timeIntervalSince1970 * 1000, priority: 2, done: false),
      .init(id: "b", title: "Call the dentist", due: Date().timeIntervalSince1970 * 1000, priority: 0, done: false),
    ],
    titles: [])

  /// Tasks for today: overdue and due today, open ones first; plus ones completed today.
  func todayTasks(now: Date = .now) -> [Task] {
    let end = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400)).timeIntervalSince1970 * 1000
    return tasks
      .filter { ($0.due ?? .infinity) < end }
      .sorted { a, b in a.done != b.done ? !a.done : (a.due ?? 0) < (b.due ?? 0) }
  }

  func openTodayCount(now: Date = .now) -> Int { todayTasks(now: now).filter { !$0.done }.count }
}

// MARK: - Style

private extension Color {
  static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
  }
  static let widgetBackground = dynamic(0xF7F6F2, 0x1E1E1C)
  static let accent = dynamic(0x5E8B73, 0x7FA793)
  static let ink = dynamic(0x2B2A27, 0xECE9E3)
  static let secondaryInk = dynamic(0x6F6B64, 0xA29E96)
  static let urgent = dynamic(0xB0473A, 0xDF8B7E)
}

private extension UIColor {
  convenience init(hex: UInt32) {
    self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
              blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
  }
}

private struct LockedMessage: View {
  let snapshot: WidgetSnapshot?
  var body: some View {
    VStack(spacing: 6) {
      Image(systemName: snapshot == nil ? "square.and.pencil" : "lock.fill").font(.title3).foregroundStyle(Color.accent)
      Text(snapshot == nil ? "Open Notes to set up this widget" : snapshot!.appLocked ? "Notes is locked" : "Content hidden")
        .font(.footnote).multilineTextAlignment(.center).foregroundStyle(Color.secondaryInk)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

// MARK: - Quick Note

struct QuickNoteWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "QuickNote", provider: SnapshotProvider()) { entry in
      QuickNoteView(entry: entry).containerBackground(Color.widgetBackground, for: .widget)
    }
    .configurationDisplayName("Quick Note")
    .description("Start a new note or task in one tap.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
  }
}

struct QuickNoteView: View {
  @Environment(\.widgetFamily) private var family
  let entry: SnapshotEntry

  var body: some View {
    switch family {
    case .accessoryCircular:
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: "square.and.pencil").font(.title3)
      }
      .widgetURL(SharedContainer.link("new-note"))
      .accessibilityLabel("New note")
    case .accessoryRectangular:
      HStack {
        Image(systemName: "square.and.pencil").font(.title3)
        VStack(alignment: .leading) {
          Text("New Note").font(.headline)
          Text("Tap to write").font(.caption)
        }
        Spacer(minLength: 0)
      }
      .widgetURL(SharedContainer.link("new-note"))
    case .systemMedium:
      HStack(spacing: 10) {
        action("New Note", "square.and.pencil", "new-note")
        action("New Task", "checkmark.circle", "new-task")
        action("Search", "magnifyingglass", "search")
      }
    default:
      VStack(alignment: .leading, spacing: 4) {
        Image(systemName: "square.and.pencil").font(.title).foregroundStyle(Color.accent)
        Spacer()
        Text("New Note").font(.headline).foregroundStyle(Color.ink)
        Link(destination: SharedContainer.link("new-task")) {
          Label("Task", systemImage: "checkmark.circle").font(.caption).foregroundStyle(Color.secondaryInk)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      .widgetURL(SharedContainer.link("new-note"))
    }
  }

  private func action(_ title: String, _ icon: String, _ path: String) -> some View {
    Link(destination: SharedContainer.link(path)) {
      VStack(spacing: 8) {
        Image(systemName: icon).font(.title2).foregroundStyle(Color.accent)
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(RoundedRectangle(cornerRadius: 14).fill(Color.accent.opacity(0.1)))
    }
  }
}

// MARK: - Recent Notes

struct RecentNotesWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "RecentNotes", provider: SnapshotProvider()) { entry in
      RecentNotesView(entry: entry).containerBackground(Color.widgetBackground, for: .widget)
    }
    .configurationDisplayName("Recent Notes")
    .description("The notes you edited most recently. Locked notes are never shown.")
    .supportedFamilies([.systemMedium, .systemLarge, .accessoryRectangular])
  }
}

struct RecentNotesView: View {
  @Environment(\.widgetFamily) private var family
  let entry: SnapshotEntry

  var body: some View {
    guard let snap = entry.snapshot, snap.showsContent else {
      return AnyView(LockedMessage(snapshot: entry.snapshot).widgetURL(SharedContainer.link("notes")))
    }
    if family == .accessoryRectangular {
      return AnyView(
        VStack(alignment: .leading, spacing: 1) {
          Label("Recent", systemImage: "doc.text").font(.caption2.weight(.semibold))
          if let n = snap.notes.first {
            Text(n.title).font(.headline).lineLimit(1).privacySensitive()
            Text(n.preview).font(.caption).lineLimit(1).privacySensitive()
          } else {
            Text("No notes yet").font(.caption)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(SharedContainer.link(snap.notes.first.map { "note/\($0.id)" } ?? "notes")))
    }
    let count = family == .systemLarge ? 6 : 3
    return AnyView(
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          Text("Recent Notes").font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
          Spacer()
          Link(destination: SharedContainer.link("new-note")) {
            Image(systemName: "square.and.pencil").font(.subheadline).foregroundStyle(Color.accent)
          }
          .accessibilityLabel("New note")
        }
        .padding(.bottom, 6)
        if snap.notes.isEmpty {
          Spacer()
          Text("Your notes will appear here.").font(.footnote).foregroundStyle(Color.secondaryInk)
          Spacer()
        } else {
          ForEach(snap.notes.prefix(count)) { n in
            Link(destination: SharedContainer.link("note/\(n.id)")) {
              HStack(spacing: 8) {
                Text(n.emoji ?? "📝").font(.body)
                VStack(alignment: .leading, spacing: 0) {
                  Text(n.title).font(.subheadline.weight(.medium)).foregroundStyle(Color.ink).lineLimit(1)
                  if !n.preview.isEmpty {
                    Text(n.preview).font(.caption).foregroundStyle(Color.secondaryInk).lineLimit(1)
                  }
                }
                .privacySensitive()
                Spacer(minLength: 0)
              }
              .padding(.vertical, 4)
            }
          }
          Spacer(minLength: 0)
        }
      })
  }
}

// MARK: - Tasks

struct TasksWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Tasks", provider: SnapshotProvider()) { entry in
      TasksView(entry: entry).containerBackground(Color.widgetBackground, for: .widget)
    }
    .configurationDisplayName("Today's Tasks")
    .description("Tasks due today and overdue. Tick them off right from the widget.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

struct TasksView: View {
  @Environment(\.widgetFamily) private var family
  let entry: SnapshotEntry

  var body: some View {
    guard let snap = entry.snapshot, snap.showsContent else {
      if family == .accessoryInline { return AnyView(Text("Tasks")) }
      return AnyView(LockedMessage(snapshot: entry.snapshot).widgetURL(SharedContainer.link("tasks")))
    }
    let today = snap.todayTasks(now: entry.date)
    let open = today.filter { !$0.done }.count
    switch family {
    case .accessoryInline:
      return AnyView(Label(open == 0 ? "No tasks today" : "\(open) \(open == 1 ? "task" : "tasks") today", systemImage: "checkmark.circle"))
    case .accessoryCircular:
      return AnyView(
        ZStack {
          AccessoryWidgetBackground()
          VStack(spacing: -2) {
            Text("\(open)").font(.title2.weight(.semibold))
            Image(systemName: "checkmark").font(.caption2)
          }
        }
        .widgetURL(SharedContainer.link("tasks"))
        .accessibilityLabel("\(open) tasks today"))
    case .accessoryRectangular:
      return AnyView(
        VStack(alignment: .leading, spacing: 1) {
          Label("Today · \(open)", systemImage: "checkmark.circle").font(.caption2.weight(.semibold))
          ForEach(today.filter { !$0.done }.prefix(2)) { t in
            Text(t.title).font(.caption).lineLimit(1).privacySensitive()
          }
          if open == 0 { Text("All done").font(.caption) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(SharedContainer.link("tasks")))
    case .systemSmall:
      return AnyView(
        VStack(alignment: .leading, spacing: 4) {
          HStack(alignment: .firstTextBaseline) {
            Text("\(open)").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(Color.accent)
            Text("today").font(.subheadline).foregroundStyle(Color.secondaryInk)
          }
          ForEach(today.filter { !$0.done }.prefix(3)) { t in
            Text(t.title).font(.caption).foregroundStyle(Color.ink).lineLimit(1).privacySensitive()
          }
          Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(SharedContainer.link("tasks")))
    default:
      let count = family == .systemLarge ? 9 : 4
      return AnyView(
        VStack(alignment: .leading, spacing: 0) {
          HStack {
            Text("Today").font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
            Text("\(open)").font(.subheadline).foregroundStyle(Color.secondaryInk)
            Spacer()
            Link(destination: SharedContainer.link("new-task")) {
              Image(systemName: "plus.circle.fill").font(.subheadline).foregroundStyle(Color.accent)
            }
            .accessibilityLabel("New task")
          }
          .padding(.bottom, 6)
          if today.isEmpty {
            Spacer()
            Text("Nothing due today.").font(.footnote).foregroundStyle(Color.secondaryInk)
            Spacer()
          } else {
            ForEach(today.prefix(count)) { t in TaskRowView(task: t, now: entry.date) }
            Spacer(minLength: 0)
          }
        })
    }
  }
}

struct TaskRowView: View {
  let task: WidgetSnapshot.Task
  let now: Date

  var body: some View {
    HStack(spacing: 8) {
      Button(intent: ToggleTaskIntent(taskID: task.id)) {
        Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
          .font(.body)
          .foregroundStyle(task.done ? Color.accent : (task.priority >= 3 ? Color.urgent : Color.secondaryInk))
      }
      .buttonStyle(.plain)
      .accessibilityLabel(task.done ? "Mark \(task.title) as not done" : "Complete \(task.title)")
      Link(destination: SharedContainer.link("task/\(task.id)")) {
        HStack {
          Text(task.title)
            .font(.subheadline)
            .strikethrough(task.done)
            .foregroundStyle(task.done ? Color.secondaryInk : Color.ink)
            .lineLimit(1)
            .privacySensitive()
          Spacer(minLength: 0)
          if let due = task.due, !task.done, due < Calendar.current.startOfDay(for: now).timeIntervalSince1970 * 1000 {
            Text("Overdue").font(.caption2).foregroundStyle(Color.urgent)
          }
        }
      }
    }
    .padding(.vertical, 3)
  }
}

/// Ticks a task off (or back on) from the widget. The change is queued for the app, and the
/// snapshot is updated straight away so the widget reflects it.
struct ToggleTaskIntent: AppIntent {
  static var title: LocalizedStringResource = "Complete Task"
  static var isDiscoverable: Bool = false

  @Parameter(title: "Task") var taskID: String

  init() {}
  init(taskID: String) { self.taskID = taskID }

  func perform() async throws -> some IntentResult {
    guard var snap = SharedContainer.readSnapshot(), let i = snap.tasks.firstIndex(where: { $0.id == taskID }) else {
      return .result()
    }
    snap.tasks[i].done.toggle()
    try SharedContainer.enqueue(["kind": "setTaskDone", "id": taskID, "done": snap.tasks[i].done])
    SharedContainer.writeSnapshot(snap)
    return .result()
  }
}
