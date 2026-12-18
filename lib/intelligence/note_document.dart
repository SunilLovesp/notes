import '../editor/block.dart';
import '../models/models.dart';
import '../state/workspace_store.dart';
import '../sync/sync_engine.dart' as sync show fingerprint;

/// The only form in which note content may be handed to an intelligence service: plain text
/// plus light context, built by [NoteDocument.of], which refuses locked, deleted and empty notes.
class NoteDocument {
  const NoteDocument({
    required this.noteId,
    required this.title,
    required this.text,
    required this.tagNames,
    required this.collectionPath,
    required this.updatedAt,
    required this.fingerprint,
    this.truncated = false,
  });

  final String noteId;
  final String title;

  /// The note as Markdown-style plain text. Attachments appear by display name only — never
  /// by file path — and their contents aren't included.
  final String text;
  final List<String> tagNames;
  final String? collectionPath;
  final DateTime updatedAt;

  /// Changes whenever the title or content changes; use it to know when cached results
  /// (summaries, embeddings…) are stale.
  final String fingerprint;

  /// Whether [text] was cut to the length limit.
  final bool truncated;

  /// Default cap on [text] length, in characters.
  static const defaultMaxChars = 20000;

  /// A document for [n], or null if the note must not be processed: locked notes (their content
  /// is protected), notes in Recently Deleted, and empty notes.
  static NoteDocument? of(Note n, WorkspaceStore store, {int maxChars = defaultMaxChars}) {
    if (n.locked || n.deletedAt != null || n.isEmpty) return null;
    // Attachments render as their display name (e.g. "📎 Contract.pdf"); file paths and
    // file contents are never included.
    var text = blocksToMarkdown(n.blocks);
    final truncated = text.length > maxChars;
    if (truncated) text = text.substring(0, maxChars);
    return NoteDocument(
      noteId: n.id,
      title: n.title.trim(),
      text: text,
      tagNames: [for (final t in store.tagsOf(n)) t.name],
      collectionPath: n.collectionId == null ? null : store.pathLabel(n.collectionId!),
      updatedAt: n.updatedAt,
      fingerprint: sync.fingerprint([n.title.trim(), for (final b in n.blocks) (b.toJson()..remove('id'))]),
      truncated: truncated,
    );
  }

  /// Documents for every note that may be processed.
  static List<NoteDocument> all(WorkspaceStore store, {int maxChars = defaultMaxChars}) => [
    for (final n in store.notes) ?NoteDocument.of(n, store, maxChars: maxChars),
  ];
}

/// What a [SemanticIndex] (or any cache of derived data) must change to match the notes.
class IndexPlan {
  const IndexPlan({required this.upsert, required this.remove});

  /// New or changed documents.
  final List<NoteDocument> upsert;

  /// Notes to drop: deleted, emptied, or locked since they were indexed.
  final Set<String> remove;

  bool get isEmpty => upsert.isEmpty && remove.isEmpty;
}

/// Compares what's indexed ([indexed]: note id → fingerprint) with the current documents.
IndexPlan planIndexUpdate(Map<String, String> indexed, List<NoteDocument> current) {
  final byId = {for (final d in current) d.noteId: d};
  return IndexPlan(
    upsert: [
      for (final d in current)
        if (indexed[d.noteId] != d.fingerprint) d,
    ],
    remove: {
      for (final id in indexed.keys)
        if (!byId.containsKey(id)) id,
    },
  );
}
