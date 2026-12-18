/// Extension points for future intelligence features. **Nothing here is implemented in version
/// one**, and no screen uses it yet: [IntelligenceServices.none] is what the app provides, and
/// UI for a feature should only ever appear when its service is present (see [supports]).
///
/// Rules for whoever implements these (see README › Future AI):
/// - Only [NoteDocument]s go in, never raw notes. That keeps locked and deleted notes out.
/// - Processing is opt-in per feature, and prefers on-device models. Anything sent off the
///   device must be disclosed as such (and must not be described as end-to-end encrypted).
/// - Never log note content or model inputs/outputs.
/// - Results are suggestions the user accepts; nothing rewrites a note on its own.
library;

import 'note_document.dart';

export 'note_document.dart';

enum IntelligenceFeature { summaries, grammar, semanticSearch, chat, categorization, transcription, titles }

/// Summarises a note (e.g. a few sentences or bullet points).
abstract interface class NoteSummarizer {
  Future<String> summarize(NoteDocument doc, {int maxSentences = 3});
}

/// A suggested change to a span of plain text.
class TextCorrection {
  const TextCorrection({required this.start, required this.end, required this.replacement, this.reason});
  final int start;
  final int end;
  final String replacement;
  final String? reason;
}

/// Grammar and spelling suggestions for the text of one block.
abstract interface class GrammarChecker {
  Future<List<TextCorrection>> check(String text, {String? languageCode});
}

class SemanticMatch {
  const SemanticMatch(this.noteId, this.score, {this.passage});
  final String noteId;

  /// 0–1, higher is closer.
  final double score;

  /// The most relevant excerpt, if the index keeps passages.
  final String? passage;
}

/// A searchable index of note meaning (e.g. embeddings). Kept up to date with [planIndexUpdate].
abstract interface class SemanticIndex {
  /// Fingerprints of the documents currently in the index, by note id.
  Future<Map<String, String>> indexedFingerprints();
  Future<void> upsert(List<NoteDocument> docs);
  Future<void> remove(Iterable<String> noteIds);
  Future<List<SemanticMatch>> query(String text, {int limit = 20});
}

class ChatTurn {
  const ChatTurn({required this.fromUser, required this.text, this.citedNoteIds = const []});
  final bool fromUser;
  final String text;

  /// Notes the answer was based on, so the UI can link to them.
  final List<String> citedNoteIds;
}

/// Answers questions about the user's notes, grounded in (and citing) [NoteDocument]s.
abstract interface class NotesChat {
  Stream<ChatTurn> ask(String question, {List<ChatTurn> history = const []});
}

class CategorySuggestion {
  const CategorySuggestion({this.collectionId, this.tagNames = const [], this.confidence = 0});
  final String? collectionId;
  final List<String> tagNames;
  final double confidence;
}

/// Suggests a collection and tags for a note.
abstract interface class Categorizer {
  Future<CategorySuggestion> suggest(
    NoteDocument doc, {
    required List<String> collectionPaths,
    required List<String> tagNames,
  });
}

/// Speech to text for audio attachments (`Block.file` of an audio block).
abstract interface class Transcriber {
  Future<String> transcribe(String audioFilePath, {String? languageCode});
}

/// Suggests a title for an untitled note.
abstract interface class TitleSuggester {
  Future<String?> suggestTitle(NoteDocument doc);
}

/// The intelligence services available in this build. Every one is absent in version one.
class IntelligenceServices {
  const IntelligenceServices({
    this.summarizer,
    this.grammar,
    this.semanticIndex,
    this.chat,
    this.categorizer,
    this.transcriber,
    this.titles,
  });

  /// Version one: no intelligence features.
  static const none = IntelligenceServices();

  final NoteSummarizer? summarizer;
  final GrammarChecker? grammar;
  final SemanticIndex? semanticIndex;
  final NotesChat? chat;
  final Categorizer? categorizer;
  final Transcriber? transcriber;
  final TitleSuggester? titles;

  /// Whether [feature] has a working implementation. UI must check this and show nothing
  /// otherwise — no placeholder or "coming soon" controls.
  bool supports(IntelligenceFeature feature) => switch (feature) {
    IntelligenceFeature.summaries => summarizer != null,
    IntelligenceFeature.grammar => grammar != null,
    IntelligenceFeature.semanticSearch => semanticIndex != null,
    IntelligenceFeature.chat => chat != null,
    IntelligenceFeature.categorization => categorizer != null,
    IntelligenceFeature.transcription => transcriber != null,
    IntelligenceFeature.titles => titles != null,
  };

  bool get any => IntelligenceFeature.values.any(supports);
}
