// Tesseract on the device (packages/line_reader): several lines at once, engines
// kept loaded between them.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'scan.dart' show ocrModels;

class OcrEngine {
  static const int lanes = 4; // LineReader.LANES
  static const _channel = MethodChannel('book_reader/ocr');
  static Future<String>? _data;
  static Timer? _idle;

  /// Copies the models out of the app once a run: Tesseract reads files only.
  static Future<String> _copyModels() async {
    final base = (await getApplicationDocumentsDirectory()).path;
    await Directory('$base/tessdata').create(recursive: true);
    for (final m in ocrModels) {
      final d = await rootBundle.load('assets/tessdata/$m.traineddata');
      await File('$base/tessdata/$m.traineddata').writeAsBytes(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
    }
    return base;
  }

  /// hOCR of the picture of one line. A lane reads one line at a time.
  static Future<String> read(int lane, String model, String image) async {
    _idle?.cancel();
    final String data;
    try {
      data = await (_data ??= _copyModels());
    } catch (_) {
      _data = null; // e.g. no space left: try again next time
      rethrow;
    }
    return await _channel.invokeMethod<String>('read', {'lane': lane, 'data': data, 'model': model, 'image': image}) ?? '';
  }

  /// The engines are let go once no page has been read for a while.
  static void restWhenIdle() {
    _idle?.cancel();
    _idle = Timer(const Duration(seconds: 20), () => _channel.invokeMethod<void>('rest'));
  }
}
