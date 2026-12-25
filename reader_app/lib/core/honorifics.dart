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
// «عليها السلام» is drawn almost like «عليهما السلام», and the model has one
// stand-in for both. A woman named alone before it settles which one it is;
// joined to another name («علي وفاطمة») it stays the sign of two.
final _woman = RegExp(r'(^|\s)[«(]?(فاطمة|الزهراء|زينب|خديجة|مريم|البتول|الحوراء|العقيلة|آسية|سكينة)[»)]?\s*[_©]');
final _joined = RegExp(r'(^|\s)و(فاطمة|زينب|خديجة|مريم|آسية|سكينة)(\s+(الزهراء|البتول|الحوراء|الكبرى))?\s*[_©]');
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
        _as(line[i], _spell(line[i].text, woman: _afterWoman(line, i)))
  ];
}

OcrWord _as(OcrWord w, String text) => OcrWord(text, w.conf, w.x0, w.y0, w.x1, w.y1, w.line);

String _bare(String t) => t.replaceAll(RegExp('[\u064b-\u0652\u0670]'), '');

bool _afterWoman(List<OcrWord> line, int i) {
  final t = _bare([for (var j = i < 2 ? 0 : i - 2; j <= i; j++) line[j].text].join(' '));
  return _woman.hasMatch(t) && !_joined.hasMatch(t);
}

String _spell(String t, {bool woman = false}) => t
    .replaceAllMapped(_sign, (m) => ' ${woman && '_©'.contains(m[0]!) ? 'عليها السلام' : honorifics[m[0]]!} ')
    .replaceAllMapped(RegExp(r'\s+([.،؛:!؟»)\]])'), (m) => m[1]!)
    .replaceAllMapped(RegExp(r'([(«\[])\s+'), (m) => m[1]!)
    .trim();
