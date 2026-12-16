import '../models/book_models.dart';

/// A multi-page sample so the app runs out of the box before any OCR.
/// It exercises headings, paragraphs, lists, captions, footnotes,
/// page markers with printed page numbers, mixed English text, a blank page,
/// and a low-confidence OCR block.
BookDocument buildSampleBook() {
  final blocks = <BookBlock>[];
  var n = 0;
  int page = 1;

  void add(BookBlockType type, String text, {bool low = false}) {
    n++;
    blocks.add(BookBlock(
      id: 'p${page.toString().padLeft(3, '0')}_b${n.toString().padLeft(3, '0')}',
      page: page,
      type: type,
      text: text,
      lowConfidence: low,
    ));
  }

  void newPage(int p) {
    page = p;
    n = 0;
    blocks.add(BookBlock(
      id: 'p${p.toString().padLeft(3, '0')}_marker',
      page: p,
      type: BookBlockType.pageMarker,
      text: 'صفحة $p',
      printedPage: '${p + 4}', // the printed book numbering starts later
    ));
  }

  const intro =
      'القراءة رحلة هادئة بين الأفكار، يتنقل فيها القارئ من سطر إلى سطر ومن صفحة إلى صفحة، '
      'فيجد في كل فقرة ما يضيء له جانباً من المعرفة. وقد صُمم هذا القارئ ليكون رفيقاً مريحاً لتلك الرحلة، '
      'فلا يضطرك إلى تحريك الشاشة يميناً ويساراً، بل ينساب النص أمامك بحسب حجم الخط الذي تختاره.';
  const p2 =
      'إن الكتب الممسوحة ضوئياً تحفظ شكل الصفحة الأصلية، لكنها على الهاتف تتحول إلى صور ثابتة يصعب تكبيرها. '
      'أما النص المستخرج فيمكن تكبيره وتصغيره، والبحث فيه، ونسخه، مع الإبقاء على رقم الصفحة الأصلية لكل فقرة '
      'حتى تستطيع الرجوع إليها والتحقق منها متى شئت.';
  const p3 =
      'ومن آداب القراءة أن يتخير القارئ وقتاً يصفو فيه ذهنه، وأن يدوّن ما يستوقفه من الفوائد، '
      'وأن يرجع إلى ما قرأ بين الحين والآخر؛ فإن المراجعة تثبّت العلم وتكشف ما خفي في القراءة الأولى. '
      'ولذلك وُضعت في هذا التطبيق العلامات المحفوظة، تضع إحداها عند الموضع الذي تريد الرجوع إليه، '
      'وتكتب عليها اسماً أو ملاحظة قصيرة.';
  const p4 =
      'وقد يقع في النص المستخرج آلياً شيء من الخطأ، كأن تُقرأ النقطة على غير موضعها، أو يلتبس حرف بحرف، '
      'أو يتغير رقم في جدول. فإذا شككت في كلمة فاضغط مطولاً على الفقرة واختر المقارنة مع الصفحة الأصلية.';

  // ---------------- Page 1
  add(BookBlockType.heading, 'كتاب تجريبي: فن القراءة المريحة');
  add(BookBlockType.paragraph, intro);
  add(BookBlockType.paragraph, p2);

  // ---------------- Page 2
  newPage(2);
  add(BookBlockType.heading, 'الفصل الأول: كيف تستعمل هذا القارئ');
  add(BookBlockType.paragraph, 'إليك أهم ما يمكنك فعله أثناء القراءة:');
  add(BookBlockType.listItem, '١- اضغط A+ أو A- في الشريط السفلي لتكبير الخط أو تصغيره.');
  add(BookBlockType.listItem, '٢- اضغط رقم الصفحة (صـ) في الأعلى للانتقال إلى أي صفحة.');
  add(BookBlockType.listItem, '٣- اضغط زر العلامة لحفظ موضعك، وزر العلامات لعرضها والرجوع إليها.');
  add(BookBlockType.listItem, '٤- اضغط مطولاً على أي فقرة لنسخها أو حفظ علامة عندها.');
  add(BookBlockType.paragraph, p3);

  // ---------------- Pages 3–8: chapter body with footnotes
  for (var p = 3; p <= 8; p++) {
    newPage(p);
    if (p == 5) add(BookBlockType.heading, 'الفصل الثاني: الحواشي والهوامش');
    add(BookBlockType.paragraph,
        'هذه فقرة من الصفحة $p تشرح فكرة جديدة في سياق الكتاب، وفيها إحالة إلى حاشية في أسفل الصفحة (١). $intro');
    add(BookBlockType.paragraph, p == 6 ? p4 : p2);
    if (p.isEven) add(BookBlockType.paragraph, p3);
    add(BookBlockType.footnote,
        '(١) هذه حاشية الصفحة $p، وتظهر بخط أصغر ولون أهدأ تحت خط قصير، كما في الكتب المطبوعة.');
    if (p == 5) {
      add(BookBlockType.footnote, '(٢) وهذه حاشية ثانية في الصفحة نفسها.');
    }
  }

  // ---------------- Page 9: caption + low-confidence OCR
  newPage(9);
  add(BookBlockType.heading, 'الفصل الثالث: الأشكال والتحقق');
  add(BookBlockType.paragraph, 'يوضح الشكل التالي في الكتاب الأصلي خطوات العمل من المسح الضوئي إلى القراءة.');
  add(BookBlockType.caption, 'شكل ١: من الصفحة الممسوحة إلى النص القابل للقراءة');
  add(BookBlockType.paragraph,
      'هذه الفقرة مثال على نص لم يكن محرك القراءة واثقاً منه، فيظهر بجانبه خط ملون رفيع ينبهك إلى مراجعته مع الصفحة الاصلبة.',
      low: true);

  // ---------------- Page 10: English / mixed direction
  newPage(10);
  add(BookBlockType.heading, 'Chapter 4: Mixed Arabic and English');
  add(BookBlockType.paragraph,
      'English paragraphs are laid out left-to-right automatically, while Arabic paragraphs stay right-to-left. '
      'Text always wraps to the screen width, so there is no horizontal scrolling at any font size.');
  add(BookBlockType.paragraph, 'ويمكن أن تحتوي الفقرة العربية على كلمات إنجليزية مثل Flutter و OCR دون أن يختل ترتيبها.');

  // ---------------- Page 11 is intentionally blank (image-only page in a real scan).

  // ---------------- Pages 12–16
  for (var p = 12; p <= 16; p++) {
    newPage(p);
    if (p == 12) add(BookBlockType.heading, 'الفصل الخامس: خاتمة');
    add(BookBlockType.paragraph, 'من الصفحة $p: $p3');
    add(BookBlockType.paragraph, p == 16 ? 'تمّ الكتاب التجريبي. جرّب الآن تكبير الخط، والانتقال إلى الصفحة ٣، وحفظ علامة ثم إغلاق التطبيق وفتحه من جديد.' : intro);
  }

  return BookDocument(
    bookId: 'sample-book-001',
    title: 'كتاب تجريبي: فن القراءة المريحة',
    language: 'ar',
    totalPages: 16,
    blocks: blocks,
    pageImagePattern: null,
  );
}
