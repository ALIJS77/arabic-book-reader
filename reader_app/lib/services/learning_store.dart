// What the reader teaches the app, kept on the phone and shared by all books:
//  • corrections  «wrong» → «right», with how many times each was confirmed
//    (yes) or rejected (no)
//  • words confirmed as correct
//  • letter confusions learned from the corrections (e.g. ز read instead of ر),
//    used to suggest fixes for words never seen before.
//
// A correction confirmed at least twice and never rejected is applied
// automatically to new books; anything less is only proposed.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'word_check.dart';

class LearnedCorrection {
  final String key; // storage key («d:» prefix = a diacritics correction)
  final String right; // as written by the reader
  final int yes, no;
  const LearnedCorrection(this.key, this.right, this.yes, this.no);

  /// The misread word as shown to the reader.
  String get wrong => key.startsWith('d:') ? key.substring(2) : key;

  /// True when only the tashkeel was corrected (same letters).
  bool get diacritics => key.startsWith('d:');
}

final _edgeLs = RegExp(r'^[^\p{L}\p{N}\p{M}]+|[^\p{L}\p{N}\p{M}]+$', unicode: true);

/// Key for diacritics corrections: the word exactly as written (tatweel removed).
String _exactKey(String w) => 'd:${w.replaceAll(_edgeLs, '').replaceAll('\u0640', '')}';
String _exact(String w) => w.replaceAll(_edgeLs, '').replaceAll('\u0640', '');

class LearningStore {
  static const _key = 'learn.v1';
  static const autoApplyAfter = 2;

  /// The loaded store (null until [load] finishes), read by [WordChecker].
  static LearningStore? current;

  final SharedPreferences? _prefs;
  final Map<String, Map<String, List<int>>> _pairs; // wrong → right → [yes, no]
  final Map<String, int> _trusted;
  final Map<String, int> _confusions; // "a>b" → count

  LearningStore._(this._prefs, this._pairs, this._trusted, this._confusions);

  /// In-memory store (tests).
  factory LearningStore.memory() => LearningStore._(null, {}, {}, {});

  static Future<LearningStore>? _loading;

  static Future<LearningStore> load() => _loading ??= () async {
        final p = await SharedPreferences.getInstance();
        final pairs = <String, Map<String, List<int>>>{};
        final trusted = <String, int>{};
        final conf = <String, int>{};
        try {
          final j = jsonDecode(p.getString(_key) ?? '{}') as Map<String, dynamic>;
          (j['pairs'] as Map? ?? {}).forEach((w, m) {
            pairs[w as String] = {
              for (final e in (m as Map).entries) e.key as String: [for (final x in e.value as List) (x as num).toInt()],
            };
          });
          (j['trusted'] as Map? ?? {}).forEach((w, c) => trusted[w as String] = (c as num).toInt());
          (j['conf'] as Map? ?? {}).forEach((w, c) => conf[w as String] = (c as num).toInt());
        } catch (_) {}
        return current = LearningStore._(p, pairs, trusted, conf);
      }();

  Future<void> _save() async {
    await _prefs?.setString(_key, jsonEncode({'pairs': _pairs, 'trusted': _trusted, 'conf': _confusions}));
  }

  // ------------------------------------------------------------ reading
  /// Corrections learned for [word], best first (only those confirmed more
  /// often than rejected).
  List<LearnedCorrection> correctionsFor(String word) {
    final out = <LearnedCorrection>[];
    // 1. diacritics corrections for this exact spelling, 2. letter corrections
    for (final key in [_exactKey(word), normWord(word)]) {
      final m = _pairs[key];
      if (m == null) continue;
      final list = [
        for (final e in m.entries)
          if (e.value[0] > e.value[1] && _exact(e.key) != _exact(word)) LearnedCorrection(key, e.key, e.value[0], e.value[1]),
      ]..sort((a, b) => (b.yes - 2 * b.no).compareTo(a.yes - 2 * a.no));
      out.addAll(list);
    }
    return out;
  }

  /// The correction to apply without asking: confirmed [autoApplyAfter]+
  /// times and never rejected.
  String? autoFix(String word) {
    final c = correctionsFor(word);
    if (c.isEmpty) return null;
    final best = c.first;
    return best.yes >= autoApplyAfter && best.no == 0 ? best.right : null;
  }

  bool isTrusted(String word) => (_trusted[normWord(word)] ?? 0) > 0;

  /// How often [a] was read instead of [b].
  int confusion(String a, String b) => _confusions['$a>$b'] ?? 0;

  /// Letters often read instead of [a] (most frequent first).
  List<String> confusedWith(String a) {
    final out = <(String, int)>[];
    _confusions.forEach((k, v) {
      if (v >= 2 && k.startsWith('$a>')) out.add((k.substring(a.length + 1), v));
    });
    out.sort((x, y) => y.$2.compareTo(x.$2));
    return [for (final x in out) x.$1];
  }

  List<LearnedCorrection> get allCorrections => [
        for (final w in _pairs.entries)
          for (final r in w.value.entries) LearnedCorrection(w.key, r.key, r.value[0], r.value[1]),
      ]..sort((a, b) => b.yes.compareTo(a.yes));

  int get trustedCount => _trusted.length;
  int get correctionCount => _pairs.values.fold(0, (s, m) => s + m.length);

  // ------------------------------------------------------------ teaching
  /// The reader said «wrong» is a misreading of «right» (or confirmed it again).
  Future<void> learn(String wrong, String right) async {
    final w = normWord(wrong);
    if (w.isEmpty || right.trim().isEmpty) return;
    if (w == normWord(right)) {
      // Same letters: a diacritics (tashkeel) correction, kept per exact spelling.
      if (_exact(wrong) == _exact(right)) return;
      final m = _pairs[_exactKey(wrong)] ??= {};
      (m[_exact(right)] ??= [0, 0])[0]++;
      await _save();
      return;
    }
    final m = _pairs[w] ??= {};
    (m[right] ??= [0, 0])[0]++;
    // letter confusions (same length words only, where alignment is certain)
    final r = normWord(right);
    if (r.length == w.length) {
      for (var i = 0; i < w.length; i++) {
        if (w[i] != r[i]) _confusions['${w[i]}>${r[i]}'] = (_confusions['${w[i]}>${r[i]}'] ?? 0) + 1;
      }
    }
    await _save();
  }

  /// The reader said the proposed correction «wrong» → «right» is not right here.
  Future<void> reject(String wrong, String right) async {
    final key = normWord(wrong) == normWord(right) ? _exactKey(wrong) : normWord(wrong);
    final m = _pairs[key] ??= {};
    (m[right] ??= [0, 0])[1]++;
    await _save();
  }

  /// The reader said this word is correct as read.
  Future<void> trust(String word) async {
    final n = normWord(word);
    if (n.isEmpty) return;
    _trusted[n] = (_trusted[n] ?? 0) + 1;
    await _save();
  }

  /// [key] is [LearnedCorrection.key].
  Future<void> forget(String key, String right) async {
    _pairs[key]?.remove(right);
    if (_pairs[key]?.isEmpty ?? false) _pairs.remove(key);
    await _save();
  }

  Future<void> reset() async {
    _pairs.clear();
    _trusted.clear();
    _confusions.clear();
    await _save();
  }
}
