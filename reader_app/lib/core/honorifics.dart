// Books print «عليه السلام» and the like as one small drawn sign. Its letters are
// stacked so tightly that Tesseract, which writes one letter per step across the
// image, has no room to spell them. The model writes one stand-in character for
// the whole sign instead (ocr_training/gensign.py uses the same table), and it is
// spelled out here.
import 'scan.dart' show OcrWord;

const Map<String, String> honorifics = {
  '©': 'عليه السلام',
  '_': 'عليهما السلام',
  '+': 'عليهم السلام',
  '#': 'صلى الله عليه وآله وسلم',
  '>': 'صلى الله عليه وآله',
  '<': 'صلى الله عليه وآله', // the same one, mirrored by Tesseract
  '*': 'رحمه الله',
};

final _sign = RegExp(r'[©_+#<>*]');
// One wide sign can be read twice over, as «#©». Print never sets these two
// against another sign, so the first reading is kept.
final _double = RegExp(r'(?=[©_+#<>]*[©#])([©_+#<>])[©_+#<>]+');
final _prophet = RegExp(r'(^|\s)(النبي|الرسول)\s*©');
final _letter = RegExp('[\u0621-\u064a]');
final _foreign = RegExp('[A-Za-z0-9٠-٩][©_+#<>*]|[©_+#<>*][A-Za-z0-9٠-٩]');

/// The words of one line with the stand-ins spelled out. A line without Arabic
/// letters (a row of stars between two chapters) and signs side by side are left
/// as they are.
List<OcrWord> spellHonorifics(List<OcrWord> line) {
  if (!line.any((w) => _letter.hasMatch(w.text))) return line;
  line = [
    for (final w in line)
      _double.hasMatch(w.text)
          ? _as(w, w.text.replaceAllMapped(_double, (m) => m[1]!))
          : w
  ];
  // The big sign of a heading is the hardest to tell apart. Where the readings
  // do not agree on it, the word before decides: after «النبي» it is the Prophet's.
  line = [
    for (var i = 0; i < line.length; i++)
      if (line[i].conf <= 50 && line[i].text.contains('©') && _prophet.hasMatch(_bare('${i > 0 ? line[i - 1].text : ''} ${line[i].text}')))
        _as(line[i], line[i].text.replaceFirst('©', '#'))
      else
        line[i]
  ];
  bool sign(int i) => i >= 0 && i < line.length && _sign.hasMatch(line[i].text);
  return [
    for (var i = 0; i < line.length; i++)
      if (!sign(i) || sign(i - 1) || sign(i + 1) || _sign.allMatches(line[i].text).length > 1 || _foreign.hasMatch(line[i].text))
        line[i]
      else
        _as(line[i], _spell(line[i].text))
  ];
}

OcrWord _as(OcrWord w, String text) => OcrWord(text, w.conf, w.x0, w.y0, w.x1, w.y1, w.line);

String _bare(String t) => t.replaceAll(RegExp('[\u064b-\u0652\u0670]'), '');

String _spell(String t) => t
    .replaceAllMapped(_sign, (m) => ' ${honorifics[m[0]]!} ')
    .replaceAllMapped(RegExp(r'\s+([.،؛:!؟»)\]])'), (m) => m[1]!)
    .replaceAllMapped(RegExp(r'([(«\[])\s+'), (m) => m[1]!)
    .trim();
