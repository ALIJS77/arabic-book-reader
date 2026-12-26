// dart:ffi bindings to the Rust core (libpdfar). Extraction runs in a
// background isolate and reports progress page by page.

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

typedef _OpenC = Pointer<Void> Function(Pointer<Utf8>, Pointer<Pointer<Utf8>>);
typedef _StrOfDocC = Pointer<Utf8> Function(Pointer<Void>);
typedef _PageC = Pointer<Utf8> Function(Pointer<Void>, Uint32);
typedef _PageD = Pointer<Utf8> Function(Pointer<Void>, int);
typedef _CloseC = Void Function(Pointer<Void>);
typedef _CloseD = void Function(Pointer<Void>);
typedef _FreeC = Void Function(Pointer<Utf8>);
typedef _FreeD = void Function(Pointer<Utf8>);
typedef _EchoC = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _VerC = Uint32 Function();
typedef _VerD = int Function();
typedef _SegC = Pointer<Utf8> Function(Pointer<Uint8>, Uint32, Uint32, Uint32, Uint32, Pointer<Utf8>);
typedef _SegD = Pointer<Utf8> Function(Pointer<Uint8>, int, int, int, int, Pointer<Utf8>);

class Pdfar {
  final DynamicLibrary _lib;
  late final _open = _lib.lookupFunction<_OpenC, _OpenC>('pdfar_open');
  late final _info = _lib.lookupFunction<_StrOfDocC, _StrOfDocC>('pdfar_info');
  late final _page = _lib.lookupFunction<_PageC, _PageD>('pdfar_extract_page');
  late final _close = _lib.lookupFunction<_CloseC, _CloseD>('pdfar_close');
  late final _free = _lib.lookupFunction<_FreeC, _FreeD>('pdfar_free');
  late final _echo = _lib.lookupFunction<_EchoC, _EchoC>('pdfar_echo');
  late final _version = _lib.lookupFunction<_VerC, _VerD>('pdfar_pipeline_version');
  late final _scanVersion = _lib.lookupFunction<_VerC, _VerD>('pdfar_scan_version');
  late final _verses = _lib.lookupFunction<_EchoC, _EchoC>('pdfar_verses');
  late final _segment = _lib.lookupFunction<_SegC, _SegD>('pdfar_segment');

  Pdfar._(this._lib);

  static Pdfar? _instance;

  /// [libraryPath] overrides the library location (used by desktop tests).
  static Pdfar load({String? libraryPath}) {
    if (_instance != null && libraryPath == null) return _instance!;
    final DynamicLibrary lib;
    if (libraryPath != null) {
      lib = DynamicLibrary.open(libraryPath);
    } else if (Platform.isAndroid) {
      lib = DynamicLibrary.open('libpdfar.so');
    } else if (Platform.isIOS || Platform.isMacOS) {
      lib = DynamicLibrary.process();
    } else if (Platform.isWindows) {
      lib = DynamicLibrary.open(Platform.environment['PDFAR_LIB'] ?? 'pdfar.dll');
    } else {
      lib = DynamicLibrary.open(Platform.environment['PDFAR_LIB'] ?? 'libpdfar.so');
    }
    final p = Pdfar._(lib);
    if (libraryPath == null) _instance = p;
    return p;
  }

  int get pipelineVersion => _version();
  int get scanVersion => _scanVersion();

  /// Cuts a rendered scanned page into lines/words. [pixels] has [channels]
  /// bytes per pixel (1 or 4) and [stride] bytes per row. Writes the word strip
  /// PNG to [stripPath]; returns the layout JSON (or `{"error": ...}`).
  String segment(List<int> pixels, int width, int height, int stride, int channels, String stripPath) {
    final buf = malloc<Uint8>(pixels.length);
    final out = stripPath.toNativeUtf8();
    try {
      buf.asTypedList(pixels.length).setAll(0, pixels);
      return _take(_segment(buf, width, height, stride, channels, out));
    } finally {
      malloc.free(buf);
      malloc.free(out);
    }
  }

  String _take(Pointer<Utf8> p) {
    if (p == nullptr) throw StateError('pdfar returned null');
    try {
      return p.toDartString();
    } finally {
      _free(p);
    }
  }

  /// Returns its input through the native library (UTF-8 round trip test).
  String echo(String s) {
    final c = s.toNativeUtf8();
    try {
      return _take(_echo(c));
    } finally {
      malloc.free(c);
    }
  }

  /// Verses among OCR words: JSON `[[text, confidence], …]` in, JSON list of
  /// passages with their words from the Mushaf out.
  String versesJson(String words) {
    final c = words.toNativeUtf8();
    try {
      return _take(_verses(c));
    } finally {
      malloc.free(c);
    }
  }

  /// Opens [path]; returns a handle or throws with the core's (Arabic) message.
  Pointer<Void> open(String path) {
    final c = path.toNativeUtf8();
    final err = malloc<Pointer<Utf8>>();
    err.value = nullptr;
    try {
      final h = _open(c, err);
      if (h == nullptr) {
        final msg = err.value == nullptr ? 'تعذّر فتح الملف' : _take(err.value);
        throw PdfarException(msg);
      }
      return h;
    } finally {
      malloc.free(c);
      malloc.free(err);
    }
  }

  String infoJson(Pointer<Void> h) => _take(_info(h));
  String pageJson(Pointer<Void> h, int index) => _take(_page(h, index));
  void close(Pointer<Void> h) => _close(h);
}

class PdfarException implements Exception {
  final String message;
  PdfarException(this.message);
  @override
  String toString() => message;
}

/// Events of a background extraction.
sealed class ExtractEvent {}

class ExtractInfo extends ExtractEvent {
  final Map<String, dynamic> info;
  ExtractInfo(this.info);
}

class ExtractPage extends ExtractEvent {
  final int index;
  final Map<String, dynamic> page;
  ExtractPage(this.index, this.page);
}

class ExtractDone extends ExtractEvent {}

class ExtractError extends ExtractEvent {
  final String message;
  ExtractError(this.message);
}

/// Extracts every page of [path] in a background isolate.
Stream<ExtractEvent> extractInBackground(String path, {String? libraryPath}) {
  final controller = StreamController<ExtractEvent>();
  final port = ReceivePort();
  Isolate? isolate;
  port.listen((msg) {
    final m = msg as List;
    switch (m[0] as String) {
      case 'info':
        controller.add(ExtractInfo(jsonDecode(m[1] as String) as Map<String, dynamic>));
      case 'page':
        controller.add(ExtractPage(m[1] as int, jsonDecode(m[2] as String) as Map<String, dynamic>));
      case 'done':
        controller.add(ExtractDone());
        controller.close();
        port.close();
      case 'error':
        controller.add(ExtractError(m[1] as String));
        controller.close();
        port.close();
      default: // uncaught isolate error: [message, stack]
        controller.add(ExtractError('${m[0]}'));
        controller.close();
        port.close();
    }
  });
  () async {
    try {
      isolate = await Isolate.spawn(_worker, [port.sendPort, path, libraryPath], onError: port.sendPort);
    } catch (e) {
      controller.add(ExtractError('$e'));
      await controller.close();
      port.close();
    }
  }();
  controller.onCancel = () {
    isolate?.kill(priority: Isolate.immediate);
    port.close();
  };
  return controller.stream;
}

void _worker(List args) {
  final send = args[0] as SendPort;
  final path = args[1] as String;
  final libraryPath = args[2] as String?;
  try {
    final p = Pdfar.load(libraryPath: libraryPath);
    final h = p.open(path);
    try {
      final info = p.infoJson(h);
      send.send(['info', info]);
      final count = (jsonDecode(info) as Map)['page_count'] as int;
      for (var i = 0; i < count; i++) {
        send.send(['page', i, p.pageJson(h, i)]);
      }
    } finally {
      p.close(h);
    }
    send.send(['done']);
  } catch (e) {
    send.send(['error', '$e']);
  }
}
