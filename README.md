# Notes

A minimalist, Notion-inspired notes and tasks app for iOS, built with Flutter.

## Run

```sh
flutter pub get
flutter run            # pick an iOS simulator or device
flutter test
```

## Structure

```
lib/
  main.dart, app.dart          entry point, theme + onboarding/shell switch
  theme/                       palette, accent colours, SF Pro type ramp, ThemeData
  models/                      Note, TaskItem, Collection, Activity, DashboardSection
  state/                       SettingsStore (prefs, account, dashboard layout), WorkspaceStore (data)
  services/                    Sign in with Apple, iCloud sync status
  navigation.dart              how notes, tasks, sheets and search are opened
  widgets/                     cards, grouped lists, item rows, pickers
  features/
    onboarding/                welcome → intro → account → workspace → theme → iCloud → privacy
    shell/                     tab bar + floating quick-create button
    home/                      dashboard + customize sheet
    notes/ tasks/ collections/ settings/ search/ templates/ quick_create/
```

Settings live in `shared_preferences`. The workspace (notes, tasks, collections) is a JSON file in
Application Support, written atomically (temp file + rename). Typing is saved in 300 ms batches, and
everything is written immediately when you leave a note or the app goes to the background. If the
file can't be read it is set aside (`workspace.json.corrupt-…`), never overwritten. Images, files
and audio are copied into `Application Support/attachments`; unreferenced files are removed at startup.

### Block editor (`lib/editor/`)

- `block.dart` – 18 block types, the `Block` model, Markdown import/export (previews, search, paste).
- `rich_text.dart` – per-character formatting (bold, italic, underline, strikethrough, inline code,
  9 text colours, 9 highlights, links) stored as compact runs.
- `block_text_controller.dart` – a `TextEditingController` that keeps formatting in step with edits.
  Each field starts with an invisible zero-width character so Backspace at the start of a block can
  be detected on iOS.
- `document_controller.dart` – structure, focus, slash menu, Markdown shortcuts and undo/redo.
- `block_widgets.dart`, `media_blocks.dart`, `editor_toolbar.dart`, `editor_actions.dart` – UI.

Typing shortcuts: `# `, `## `, `### `, `- `, `1. `, `[] `, `> ` and ```` ``` ```` at the start of a line.

### Security and privacy (`lib/security/`)

- **App Lock**: Face ID / Touch ID with the device passcode as fallback (LocalAuthentication
  `.deviceOwnerAuthentication`), lock delay, and an app-switcher privacy cover.
- **Locked notes**: note content encrypted with AES-256-GCM (pointycastle). The key is generated on
  device and stored in the Keychain (`WhenUnlockedThisDeviceOnly`). Open locked notes are decrypted
  only in memory and re-encrypted on every save, so plaintext never reaches disk. A **recovery key**
  (hex) can be shown and entered on another device.
- **Files**: workspace, attachments and backups use iOS Data Protection `complete`; attachments are
  stored under random names in the app's private Application Support folder.
- **Logs**: `logError` records only error types, never messages (which can quote note text). No analytics.
- **Not end-to-end encryption.** Synced data is protected by Apple's standard iCloud encryption; the app
  only adds encryption for locked notes, whose key stays on the device unless you copy the recovery key.

### iCloud sync (`lib/sync/`)

Offline-first sync engine in Dart over a CloudKit transport (`CloudSync` in `AppDelegate.swift`,
private database, custom zone, change tokens, `ifServerRecordUnchanged` saves). Local changes are found by
fingerprinting each entity; versions already seen are skipped by change tag. Conflicts: notes keep the
newest edit and save the other version as a "(conflicted copy)" note; an edit beats a delete; a note open in
the editor is never overwritten. Retries back off (5 s → 5 min); expired tokens and deleted zones recover
automatically. Syncs on launch, on resume, after edits and every 5 minutes while open.

**Enabling CloudKit requires the paid Apple Developer Program.** With a paid team: in Xcode add the
*iCloud* capability with *CloudKit* and the container `iCloud.com.sunillovesp.notes`, then set
`NotesCloudKitEnabled` to `YES` in `ios/Runner/Info.plist`. Until then the app reports "Not set up" and
everything stays on the device.

### Settings, backup and export

Settings has pages for Appearance, Themes (accent + tone), Typography (note font, size, spacing),
Editor, Sorting & Layout, Notifications, Face ID & Locked Notes, Privacy, iCloud Sync, Storage, Export
(Markdown zip), Backup (zip backup/restore + 7 daily automatic snapshots), Account and About.

### Search, tags, templates, attachments, reminders

- **Search** (`lib/features/search/`): offline search across note titles and contents, folders, tags,
  task titles and templates. Operators: `tag:work`, `#work`, `folder:projects` (includes sub-folders),
  `type:task|note|folder|tag|template`, `is:pinned|favorite|open|done`, quoted values. Filters for
  type, date (today / 7 / 30 days), pinned and favorites; suggestions while typing; recent searches;
  matches highlighted in titles and snippets.
- **Tags** (`lib/features/tags/`): multiple coloured tags per note, filter in Notes › View options,
  management screen (rename, colour, delete with Undo, multi-select merge). Renaming onto an existing
  name offers a merge; near-duplicates ("Work", "work") are detected and can be merged in one tap.
- **Templates** (`lib/state/templates.dart`, `lib/features/templates/`): gallery of 10 built-ins with
  previews, plus "Save as template" from any note. `{{date}}` in a template title becomes today's date.
- **Attachments**: photo library and camera (image_picker), document scanning (VisionKit → PDF),
  files/PDFs (system document picker), audio recording (AVAudioRecorder). Quick Look previews and
  thumbnails, rename, share (system share sheet), remove. Native code lives in
  `ios/Runner/AppDelegate.swift` (`NativeBridge`, channel `notes/native`).
- **Reminders** (`lib/services/reminders.dart`): note and task reminders as local notifications,
  repeating (daily, weekdays, weekly, monthly, yearly), Snooze and Mark as Done actions (handled in a
  background isolate when the app is closed; "done" is queued and applied on next launch/resume), and
  preferences in Settings (on/off, sound, default time, snooze length, test notification).
  Repeating tasks move to their next date when completed.

### Tasks (`lib/features/tasks/`)

- Views: Today, Upcoming (grouped by day), Overdue (with "Move all to today"), Completed (grouped by
  completion day, "Clear completed") and All. Quick-add field uses the current view's date.
- Priorities None/Low/Medium/High/Urgent, subtasks (reorderable), due dates, categories (editable
  labels: Errands, Calls, Home, Health, Finance, Learning), collections, and links to notes (notes
  show their linked tasks). Filter by priority/category/collection/linked; sort by due date,
  priority, title or recently added.
- Reminders are real local notifications (`flutter_local_notifications`). Permission is asked the
  first time a reminder is set; tapping a notification opens the task. Notifications are re-synced
  at launch.
- The editor works on a copy: Save applies, closing with unsaved changes asks first.

### Folders and collections (`lib/features/collections/`)

- Default collections: Personal, Work, Projects, Ideas, Study, Journal, plus a built-in **Archive**.
  The Archive *is* the notes archive: moving a note into it archives the note; it can't be deleted,
  renamed, moved or nested into. Defaults are created once; deleted ones aren't recreated.
- Folders nest to any depth. Move, rename, delete (keep or delete contents, with Undo), favorite,
  emoji icon and 9 colours. Each folder has its own sort (Manual, Name, Last edited, Date created)
  and search that covers sub-folders.
- Drag and drop: long-press a folder or note and drop it on the middle of a folder to move it in,
  or near a row's top/bottom edge to reorder (this switches that folder to Manual sorting). A banner
  appears while dragging for moving an item up a level. A long press without moving opens the menu.
  VoiceOver users get Move up / Move down / Folder options actions instead.

### Notes management

- Long-press a note: Rename, Pin, Favorite, Duplicate, Move, Archive, Select, Delete.
- Swipe right to archive, left to delete. Delete, archive, move and duplicate can all be undone from the toast.
- Deleted notes go to **Recently Deleted** (bottom of the Notes tab) and are purged after 30 days.
- **Select Notes** (⋯ menu, or long-press → Select) for bulk pin, favorite, move, duplicate, archive and delete.
- List/grid toggle, plus **View options** for sort (last edited, created, title A–Z / Z–A) and filters
  (collection including sub-folders, last edited). Sort order and layout are remembered.

### Notes Plus (`lib/premium/`)

Freemium. **Always free:** writing and editing notes and tasks, collections, tags, search,
reminders, attachments, Face ID and locked notes, iCloud sync, Markdown export and backups. Nothing
a user created is ever locked away: if Plus ends, Plus themes/fonts/Home widgets fall back to the
defaults (the choices are remembered), and existing templates and smart lists stay usable.

Plus adds:

- **Themes:** Paper, Sepia and Slate tones; Sand, Clay and Plum accents.
- **App icons:** Midnight, Sage, Sand and Ocean (alternate icon sets in `Assets.xcassets`,
  `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`).
- **Advanced templates:** Project Planner, Weekly Planner, Study Notes, Travel Planner, Habit
  Tracker, and saving your own notes as templates.
- **Version history** (`lib/state/version_history.dart`): versions are recorded on this device when
  a note is opened and closed and every 10 minutes while editing (only when something changed), up
  to 50 per note for 90 days, in `versions.json` with the same file protection as the workspace.
  Locked notes are never recorded, and locking a note deletes its history. Restore (undoable) or
  restore as a copy. Recording happens for everyone; browsing needs Plus.
- **Home widgets:** Writing stats, This week (agenda), Rediscover.
- **Advanced export:** a note as PDF (editor ⋯ menu; Roboto is bundled for this, emoji are left
  out) and all notes as an HTML website zip (Settings › Export).
- **Note fonts:** Serif, Classic, Humanist, Mono.
- **Smart lists:** save a search (bookmark button in Search) — listed in Collections and Search,
  synced like other data.

Purchases use **StoreKit 2** (`PlusStore` in `AppDelegate.swift`; `PlusStore` in
`lib/premium/plus.dart`): yearly with a 1-week free trial, monthly, and lifetime. Product IDs are
`com.sunillovesp.notes.plus.{yearly,monthly,lifetime}`. Entitlements are re-checked at launch and on
`Transaction.updates`; offline launches keep Plus until the cached expiry plus 3 days.

- **Testing purchases locally:** in Xcode, *Product › Scheme › Edit Scheme › Run › Options ›
  StoreKit Configuration* → `Notes.storekit`, then run from Xcode.
- **Real sales** need the paid Apple Developer Program and the three products created in App Store
  Connect with the same IDs.
- **Trying Plus without a purchase:** debug builds have *Settings › Notes Plus › Unlock Plus for
  testing*. For a release build on your own device, build with
  `flutter run --release --dart-define=NOTES_PLUS_DEV_UNLOCK=true`. Never ship that flag.

### iPhone integration (`ios/NotesWidgets`, `ios/NotesShare`, `ios/Runner/SystemIntegration.swift`)

- **Widgets** (WidgetKit, iOS 17+): *Quick Note* (Home Screen small/medium, Lock Screen circular and
  rectangular), *Recent Notes* (medium, large, Lock Screen rectangular) and *Today's Tasks* (all sizes
  including Lock Screen inline/circular/rectangular) with tick-off checkboxes that work right on the widget.
- **Share Sheet** extension: saves text, links, photos, videos, PDFs and other files as a new note.
- **Siri & Shortcuts** (App Intents, iOS 17+): New Note, Add Task, Search Notes, Show Today's Tasks, Open
  Note — with Siri phrases, and all available in the Shortcuts app.
- **Native pickers:** the system photo picker (runs out of process — no Photos permission needed, and none is
  requested) and the system document picker; camera and microphone ask only when first used.

How it fits together: the app, widgets and Share extension share the App Group
`group.com.sunillovesp.notes`. The app publishes `widgets/snapshot.json` (only what widgets/Siri may show:
never locked notes; nothing at all with App Lock on or *Settings › Widgets & Siri › Show content in widgets*
off) and reloads widgets when it changes. Extensions and intents never touch the workspace: they queue items
in `inbox/`, which the app imports at launch, on resume, or straight away if it's running. Links
(`com.sunillovesp.notes://note/<id>`, `new-note`, `new-task`, `task/<id>`, `search?q=`, `tasks`) open the
right screen. App Groups work with the free personal team (checked); the two extensions use their own App
IDs (`…notes.widgets`, `…notes.share`).

### Performance and reliability

- **Launch:** the workspace file is parsed on a background isolate before the first frame.
- **Saving while typing:** only the open note is written (to a small journal) a few times a second; the full
  workspace is written after a 2-second pause, at least every 15 seconds, and whenever you leave the note or
  the app. If the app is killed mid-edit, the journal is replayed at the next launch.
- **Search:** lower-cased text is cached per note and snippets are built only for rows on screen — a search
  over 5,000 notes takes a few milliseconds.
- **Large attachments:** imports, backups, exports and shared files stream from disk (never loaded whole
  into memory); images are decoded at display size.
- **Data protection:** files written by renaming a temp file over the original get their protection class
  re-applied after every write.
- `test/performance_test.dart` covers 5,000-note search, journaling and crash recovery, background parsing,
  and a 24 MB attachment through backup and restore. The app was run on iPhone SE (3rd gen) / iOS 17.5,
  iPhone 16 / iOS 18.0, iPhone 17 Pro Max / iOS 26.2 and iPhone 18 Pro / iOS 27.3 simulators.

### Future AI (`lib/intelligence/`) — not in version one

Version one has **no AI features and no AI buttons or placeholders**. The architecture leaves room for
them:

- **Service interfaces** for each planned feature — `NoteSummarizer` (summaries), `GrammarChecker`,
  `SemanticIndex` (semantic search), `NotesChat` (chat with your notes, with citations),
  `Categorizer` (collection/tag suggestions), `Transcriber` (audio blocks), `TitleSuggester`.
  `IntelligenceServices` holds them; the app provides `IntelligenceServices.none`. Any UI must check
  `supports(feature)` and show nothing when it's false.
- **`NoteDocument`** is the only way note content may reach a service: plain text with tags and
  collection, attachments by display name only. It returns nothing for locked, deleted or empty
  notes, and carries a content fingerprint for caching (pinning or moving doesn't change it).
- **`planIndexUpdate`** works out what an index or cache must add, update or drop — including notes
  that were locked or deleted since they were indexed.
- **Forward-compatible data:** unknown fields on notes and blocks, and unknown top-level sections of
  the workspace, are kept through load, save, sync, backup restore and undo. A future version can add
  e.g. a summary or a transcript without this version erasing it. Locking a note drops those fields.

Rules for implementing them: opt-in per feature; prefer on-device processing (Apple's on-device
models, Speech framework); say clearly when content leaves the device and never call that end-to-end
encrypted; never log note content or model input/output; results are suggestions the user accepts.
Tests in `test/intelligence_test.dart` fail if UI code starts using the module or shows "AI" text
before then.

## Setup still required in Xcode

- **Sign in with Apple:** open `ios/Runner.xcworkspace`, select the Runner target →
  Signing & Capabilities → add **Sign In with Apple**, and pick a team whose App ID has it enabled.
  Without it, the button shows an error and Guest mode still works.
- **iCloud sync:** see *iCloud sync* above (needs the paid Developer Program).
- **In-app purchases:** see *Notes Plus* above.
