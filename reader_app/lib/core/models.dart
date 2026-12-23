// Data returned by the Rust core (pdfar). The text in these objects is the
// book's text exactly as drawn in the PDF; the app never modifies it.

enum PageState { exact, exactWithNotes, originalImage }

PageState _state(String s) => switch (s) {
      'EXACT' => PageState.exact,
      'EXACT_WITH_NOTES' => PageState.exactWithNotes,
      _ => PageState.originalImage,
    };

class VerseMatch {
  final String bookText;
  final int sura;
  final String suraName;
  final int ayaFrom, ayaTo;
  final String mushafText;
  final List<(String, String)> letterDiffs;
  final int markDiffWords;
  final int bookWords;
  final List<String> alsoIn;
  final String? citation;
  final bool? citationAgrees;

  VerseMatch.fromJson(Map<String, dynamic> j)
      : bookText = j['book_text'] as String,
        sura = j['sura'] as int,
        suraName = j['sura_name'] as String,
        ayaFrom = j['aya_from'] as int,
        ayaTo = j['aya_to'] as int,
        mushafText = j['mushaf_text'] as String,
        letterDiffs = [for (final d in j['letter_diffs'] as List) ((d as List)[0] as String, d[1] as String)],
        markDiffWords = j['mark_diff_words'] as int,
        bookWords = j['book_words'] as int,
        alsoIn = [for (final s in (j['also_in'] as List? ?? const [])) s as String],
        citation = j['citation'] as String?,
        citationAgrees = j['citation_agrees'] as bool?;

  String get label => ayaFrom == ayaTo ? '$suraName $ayaFrom' : '$suraName $ayaFrom–$ayaTo';
}

class Paragraph {
  final String text;
  final List<VerseMatch> verses;

  Paragraph.fromJson(Map<String, dynamic> j)
      : text = j['text'] as String,
        verses = [for (final v in j['verses'] as List) VerseMatch.fromJson(v as Map<String, dynamic>)];
}

class PageResult {
  final int page; // 1-based
  final PageState state;
  final List<String> reasons;
  final List<String> notes;
  final List<String> lines;
  final List<Paragraph> paragraphs;
  final double width, height;

  PageResult.fromJson(Map<String, dynamic> j)
      : page = j['page'] as int,
        state = _state(j['state'] as String),
        reasons = [for (final s in j['reasons'] as List) s as String],
        notes = [for (final s in j['notes'] as List) s as String],
        lines = [for (final s in j['lines'] as List) s as String],
        paragraphs = [for (final p in j['paragraphs'] as List) Paragraph.fromJson(p as Map<String, dynamic>)],
        width = (j['width'] as num).toDouble(),
        height = (j['height'] as num).toDouble();
}

class DocInfo {
  final int pipelineVersion;
  final String sha256;
  final int pageCount;

  DocInfo.fromJson(Map<String, dynamic> j)
      : pipelineVersion = j['pipeline_version'] as int,
        sha256 = j['sha256'] as String,
        pageCount = j['page_count'] as int;
}
