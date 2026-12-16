// Data models for the reader: book, blocks, checkpoints and preferences.

enum BookBlockType { heading, paragraph, listItem, caption, footnote, poetry, pageMarker, unknown }

BookBlockType bookBlockTypeFromString(String? value) {
  switch ((value ?? '').trim().toLowerCase()) {
    case 'heading':
    case 'title':
      return BookBlockType.heading;
    case 'paragraph':
    case 'text':
      return BookBlockType.paragraph;
    case 'list_item':
    case 'list':
      return BookBlockType.listItem;
    case 'caption':
      return BookBlockType.caption;
    case 'footnote':
    case 'note':
      return BookBlockType.footnote;
    case 'poetry':
    case 'poem':
      return BookBlockType.poetry;
    case 'page_marker':
      return BookBlockType.pageMarker;
    default:
      return BookBlockType.unknown;
  }
}

String bookBlockTypeToString(BookBlockType t) {
  switch (t) {
    case BookBlockType.heading:
      return 'heading';
    case BookBlockType.paragraph:
      return 'paragraph';
    case BookBlockType.listItem:
      return 'list_item';
    case BookBlockType.caption:
      return 'caption';
    case BookBlockType.footnote:
      return 'footnote';
    case BookBlockType.poetry:
      return 'poetry';
    case BookBlockType.pageMarker:
      return 'page_marker';
    case BookBlockType.unknown:
      return 'paragraph';
  }
}

int _asInt(dynamic v, int fallback) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim()) ?? fallback;
  return fallback;
}

double _asDouble(dynamic v, double fallback) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim()) ?? fallback;
  return fallback;
}

/// Where a line of a block sits on the original page (coordinates 0..1).
class SourceLine {
  final String text;
  final double x0, y0, x1, y1;

  /// OCR confidence (0-100) of each word of [text], if known.
  final List<int>? wc;

  const SourceLine(this.text, this.x0, this.y0, this.x1, this.y1, {this.wc});

  factory SourceLine.fromJson(Map<String, dynamic> j) {
    final b = (j['b'] as List).map((e) => (e as num).toDouble()).toList();
    final c = j['c'];
    return SourceLine((j['t'] ?? '').toString(), b[0], b[1], b[2], b[3],
        wc: c is List ? c.map((e) => (e as num).toInt()).toList() : null);
  }

  Map<String, dynamic> toJson() {
    double r(double v) => (v * 10000).roundToDouble() / 10000;
    return {'t': text, 'b': [r(x0), r(y0), r(x1), r(y1)], if (wc != null) 'c': wc};
  }

  SourceLine withText(String t, {List<int>? wc}) => SourceLine(t, x0, y0, x1, y1, wc: wc ?? this.wc);
}

class BookBlock {
  final String id;
  final int page;
  final BookBlockType type;
  final String text;
  final String? printedPage;
  final bool lowConfidence;

  /// Original-page positions of this block's lines (null if unknown).
  final List<SourceLine>? source;

  /// True once the reader corrected this block by hand or by re-reading.
  final bool edited;

  const BookBlock({
    required this.id,
    required this.page,
    required this.type,
    required this.text,
    this.printedPage,
    this.lowConfidence = false,
    this.source,
    this.edited = false,
  });

  BookBlock copyWith(
          {String? text, List<SourceLine>? source, bool? edited, bool? lowConfidence, BookBlockType? type}) =>
      BookBlock(
        id: id,
        page: page,
        type: type ?? this.type,
        text: text ?? this.text,
        printedPage: printedPage,
        lowConfidence: lowConfidence ?? this.lowConfidence,
        source: source ?? this.source,
        edited: edited ?? this.edited,
      );

  /// Character range of each source line inside [text], or null if the text
  /// no longer matches the lines (e.g. after a manual edit).
  List<(int, int)>? lineRanges() {
    final src = source;
    if (src == null || src.isEmpty) return null;
    final out = <(int, int)>[];
    var cursor = 0;
    for (final l in src) {
      final t = l.text.trim();
      final i = text.indexOf(t, cursor);
      if (t.isEmpty || i < 0) return null;
      out.add((i, i + t.length));
      cursor = i + t.length;
    }
    return out;
  }

  factory BookBlock.fromJson(Map<String, dynamic> json, {int index = 0, int fallbackPage = 1}) {
    final page = _asInt(json['page'], fallbackPage);
    return BookBlock(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? json['id'] as String
          : 'p${page.toString().padLeft(3, '0')}_auto$index',
      page: page < 1 ? 1 : page,
      type: bookBlockTypeFromString(json['type'] as String?),
      text: (json['text'] ?? '').toString(),
      printedPage: json['printed_page']?.toString(),
      lowConfidence: json['low_confidence'] == true,
      source: json['src'] is List
          ? (json['src'] as List)
              .whereType<Map>()
              .map((m) => SourceLine.fromJson(Map<String, dynamic>.from(m)))
              .toList()
          : null,
      edited: json['edited'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'page': page,
        'type': bookBlockTypeToString(type),
        'text': text,
        if (printedPage != null) 'printed_page': printedPage,
        if (lowConfidence) 'low_confidence': true,
        if (source != null) 'src': source!.map((l) => l.toJson()).toList(),
        if (edited) 'edited': true,
      };
}

class BookDocument {
  final String bookId;
  final String title;
  final String language;
  final int totalPages;
  final List<BookBlock> blocks;

  /// e.g. "pages/page_{page:04d}.jpg" (relative to assets/) or an absolute
  /// device path such as "/storage/emulated/0/Books/x/page_{page}.jpg".
  final String? pageImagePattern;

  /// Tesseract languages used for this book ("ara" or "ara+eng").
  final String? ocrLang;

  /// Words the reader confirmed as correct (normalised); never flagged again.
  final Set<String> confirmedWords;

  BookDocument({
    this.ocrLang,
    Set<String>? confirmedWords,
    required this.bookId,
    required this.title,
    required this.language,
    required this.totalPages,
    required this.blocks,
    this.pageImagePattern,
  }) : confirmedWords = confirmedWords ?? <String>{};

  bool get isRtl => const {'ar', 'fa', 'ur', 'he'}.contains(language.toLowerCase().split(RegExp('[-_]')).first);

  factory BookDocument.fromJson(Map<String, dynamic> json) {
    final rawBlocks = json['blocks'];
    final blocks = <BookBlock>[];
    var lastPage = 1;
    if (rawBlocks is List) {
      for (var i = 0; i < rawBlocks.length; i++) {
        final b = rawBlocks[i];
        if (b is Map) {
          final block = BookBlock.fromJson(Map<String, dynamic>.from(b), index: i, fallbackPage: lastPage);
          lastPage = block.page;
          blocks.add(block);
        }
      }
    }
    final maxPage = blocks.isEmpty ? 1 : blocks.map((b) => b.page).reduce((a, b) => a > b ? a : b);
    final total = _asInt(json['total_pages'], maxPage);
    return BookDocument(
      bookId: (json['book_id'] ?? 'book').toString(),
      title: (json['title'] ?? 'كتاب بدون عنوان').toString(),
      language: (json['language'] ?? 'ar').toString(),
      totalPages: total < maxPage ? maxPage : total,
      blocks: blocks,
      pageImagePattern: json['page_image_pattern'] as String?,
      ocrLang: json['ocr_lang'] as String?,
      confirmedWords: json['confirmed'] is List ? (json['confirmed'] as List).map((e) => e.toString()).toSet() : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'book_id': bookId,
        'title': title,
        'language': language,
        'total_pages': totalPages,
        if (pageImagePattern != null) 'page_image_pattern': pageImagePattern,
        if (ocrLang != null) 'ocr_lang': ocrLang,
        if (confirmedWords.isNotEmpty) 'confirmed': confirmedWords.toList(),
        'blocks': blocks.map((b) => b.toJson()).toList(),
      };

  /// Resolves the image path for a page, or null when no images are configured.
  /// Supports `{page}` and zero-padded `{page:04d}` placeholders.
  String? pageImagePath(int page) {
    final pattern = pageImagePattern;
    if (pattern == null || pattern.isEmpty || pattern.startsWith('pdf:')) return null;
    final path = pattern.replaceAllMapped(RegExp(r'\{page(?::0?(\d+)d)?\}'), (m) {
      final width = int.tryParse(m.group(1) ?? '') ?? 0;
      return page.toString().padLeft(width, '0');
    });
    if (path.startsWith('/') || path.startsWith('file://') || path.startsWith('assets/')) {
      return path.replaceFirst('file://', '');
    }
    return 'assets/$path';
  }
}

class ReadingCheckpoint {
  final String id;
  final String bookId;
  final String blockId;
  final int page;
  final String? label;
  final String? note;
  final DateTime createdAt;

  const ReadingCheckpoint({
    required this.id,
    required this.bookId,
    required this.blockId,
    required this.page,
    required this.createdAt,
    this.label,
    this.note,
  });

  factory ReadingCheckpoint.fromJson(Map<String, dynamic> json) => ReadingCheckpoint(
        id: (json['id'] ?? DateTime.now().microsecondsSinceEpoch.toString()).toString(),
        bookId: (json['bookId'] ?? '').toString(),
        blockId: (json['blockId'] ?? '').toString(),
        page: _asInt(json['page'], 1),
        label: json['label'] as String?,
        note: json['note'] as String?,
        createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'bookId': bookId,
        'blockId': blockId,
        'page': page,
        if (label != null) 'label': label,
        if (note != null) 'note': note,
        'createdAt': createdAt.toIso8601String(),
      };
}

enum ReaderThemeMode { light, sepia, dark }

class ReaderPreferences {
  static const double minFontSize = 12;
  static const double maxFontSize = 36;
  static const List<double> lineHeights = [1.5, 1.8, 2.1, 2.4];

  /// null = the phone's default font.
  static const List<String?> fontFamilies = ['Amiri', null];
  static const List<String> fontLabels = ['أميري', 'خط الجهاز'];

  final double fontSize;
  final double lineHeight;
  final int themeIndex;
  final int fontIndex;

  /// Underline suspicious words.
  final bool markSuspicious;

  const ReaderPreferences(
      {this.fontSize = 20, this.lineHeight = 1.8, this.themeIndex = 1, this.fontIndex = 0, this.markSuspicious = true});

  String? get fontFamily => fontFamilies[fontIndex.clamp(0, fontFamilies.length - 1)];

  ReaderThemeMode get themeMode =>
      ReaderThemeMode.values[themeIndex.clamp(0, ReaderThemeMode.values.length - 1)];

  ReaderPreferences copyWith(
          {double? fontSize, double? lineHeight, int? themeIndex, int? fontIndex, bool? markSuspicious}) =>
      ReaderPreferences(
        markSuspicious: markSuspicious ?? this.markSuspicious,
        fontSize: (fontSize ?? this.fontSize).clamp(minFontSize, maxFontSize).toDouble(),
        lineHeight: (lineHeight ?? this.lineHeight).clamp(1.2, 3.0).toDouble(),
        themeIndex: (themeIndex ?? this.themeIndex) % ReaderThemeMode.values.length,
        fontIndex: (fontIndex ?? this.fontIndex) % fontFamilies.length,
      );

  factory ReaderPreferences.fromJson(Map<String, dynamic> json) => const ReaderPreferences().copyWith(
        fontSize: _asDouble(json['fontSize'], 20),
        lineHeight: _asDouble(json['lineHeight'], 1.8),
        themeIndex: _asInt(json['themeIndex'], 1),
        fontIndex: _asInt(json['fontIndex'], 0),
        markSuspicious: json['markSuspicious'] != false,
      );

  Map<String, dynamic> toJson() =>
      {
        'fontSize': fontSize,
        'lineHeight': lineHeight,
        'themeIndex': themeIndex,
        'fontIndex': fontIndex,
        'markSuspicious': markSuspicious,
      };
}
