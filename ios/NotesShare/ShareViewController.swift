import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// "Save to Notes" in the system share sheet: text, links, photos, PDFs and other files become a
/// new note. The note is queued in the shared App Group inbox and the app imports it the next
/// time it's opened (or right away if it's running).
final class ShareViewController: UIViewController {
  private lazy var model = ShareModel(context: extensionContext)

  override func viewDidLoad() {
    super.viewDidLoad()
    let host = UIHostingController(rootView: ShareView(model: model))
    addChild(host)
    host.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(host.view)
    NSLayoutConstraint.activate([
      host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      host.view.topAnchor.constraint(equalTo: view.topAnchor),
      host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
    host.didMove(toParent: self)
    Task { await model.load() }
  }
}

struct SharedAttachment: Identifiable {
  let id = UUID()
  let url: URL
  let name: String
  /// image, audio or file
  let kind: String
}

@MainActor
final class ShareModel: ObservableObject {
  @Published var title = ""
  @Published var text = ""
  @Published var link: URL?
  @Published var attachments: [SharedAttachment] = []
  @Published var loading = true
  @Published var error: String?

  private let context: NSExtensionContext?
  private let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

  init(context: NSExtensionContext?) { self.context = context }

  var canSave: Bool {
    !loading && (!title.trimmingCharacters(in: .whitespaces).isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || link != nil || !attachments.isEmpty)
  }

  func load() async {
    defer { loading = false }
    try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    let items = context?.inputItems as? [NSExtensionItem] ?? []
    for item in items {
      if title.isEmpty, let t = item.attributedTitle?.string, !t.isEmpty { title = t }
      for provider in item.attachments ?? [] {
        await load(provider, item: item)
      }
    }
  }

  private func load(_ provider: NSItemProvider, item: NSExtensionItem) async {
    if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
       !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
       let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL
    {
      link = url
      if title.isEmpty, let t = item.attributedContentText?.string, !t.isEmpty, t != url.absoluteString { title = t }
      return
    }
    if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
       !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
       let s = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String
    {
      text += (text.isEmpty ? "" : "\n\n") + s
      return
    }
    // Files: photos, videos, audio, PDFs, documents.
    let preferred: [UTType] = [.image, .movie, .audio, .pdf, .item]
    guard let type = preferred.first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) else { return }
    let typeID = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: type) ?? false } ?? type.identifier
    if let copy = await copyFile(provider, typeID) {
      let ut = UTType(typeID) ?? .item
      let kind = ut.conforms(to: .image) ? "image" : ut.conforms(to: .audio) ? "audio" : "file"
      attachments.append(SharedAttachment(url: copy, name: copy.lastPathComponent, kind: kind))
    } else {
      error = "Some items couldn't be added."
    }
  }

  /// Copies the shared file out of the provider's temporary location (it's deleted when the
  /// callback returns). Copying streams from disk, so large files are fine.
    private func copyFile(_ provider: NSItemProvider, _ typeID: String) async -> URL? {
    let suggested = provider.suggestedName
    let staging = self.staging
    return await withCheckedContinuation { cont in
      _ = provider.loadFileRepresentation(forTypeIdentifier: typeID) { url, _ in
        guard let url else { return cont.resume(returning: nil) }
        let name = suggested.map { n in
          url.pathExtension.isEmpty || n.hasSuffix(".\(url.pathExtension)") ? n : "\(n).\(url.pathExtension)"
        } ?? url.lastPathComponent
                let dir = staging.appendingPathComponent(UUID().uuidString)
        do {
          try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
          let dest = dir.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
          try FileManager.default.copyItem(at: url, to: dest)
          cont.resume(returning: dest)
        } catch {
          cont.resume(returning: nil)
        }
      }
    }
  }

  func save() {
    do {
      var files: [[String: Any]] = []
      for a in attachments {
        files.append(["path": try SharedContainer.addFile(from: a.url, name: a.name), "name": a.name, "kind": a.kind])
      }
      var item: [String: Any] = [
        "kind": "note",
        "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
        "text": text,
        "files": files,
      ]
      if let link { item["url"] = link.absoluteString }
      try SharedContainer.enqueue(item)
      cleanUp()
      context?.completeRequest(returningItems: nil)
    } catch {
      self.error = "Couldn't save. Open Notes once, then try again."
    }
  }

  func cancel() {
    cleanUp()
    context?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
  }

  private func cleanUp() { try? FileManager.default.removeItem(at: staging) }
}

struct ShareView: View {
  @ObservedObject var model: ShareModel

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Title", text: $model.title)
            .font(.headline)
          ZStack(alignment: .topLeading) {
            if model.text.isEmpty {
              Text("Add a note…").foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 4)
            }
            TextEditor(text: $model.text).frame(minHeight: 110)
          }
        }
        if let link = model.link {
          Section("Link") {
            Label(link.absoluteString, systemImage: "link").lineLimit(2)
          }
        }
        if !model.attachments.isEmpty {
          Section("Attachments") {
            ForEach(model.attachments) { a in
              Label(a.name, systemImage: a.kind == "image" ? "photo" : a.kind == "audio" ? "waveform" : "doc")
                .lineLimit(1)
            }
          }
        }
        if let error = model.error {
          Section { Text(error).foregroundStyle(.red) }
        }
      }
      .overlay {
        if model.loading { ProgressView() }
      }
      .navigationTitle("Save to Notes")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.cancel() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { model.save() }.bold().disabled(!model.canSave)
        }
      }
    }
    .tint(Color(red: 0x5E / 255, green: 0x8B / 255, blue: 0x73 / 255))
  }
}
