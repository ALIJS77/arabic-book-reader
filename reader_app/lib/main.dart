import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/book_models.dart';
import 'screens/library_screen.dart';
import 'services/book_library.dart';
import 'services/learning_store.dart';
import 'services/reader_storage_service.dart';
import 'theme/reader_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize(); // PDF engine, used to convert PDFs on the phone
  final prefs = await SharedPreferences.getInstance();
  final storage = await ReaderStorageService.create();
  await LearningStore.load(); // what you taught the word helper
  runApp(BookReaderApp(storage: storage, library: BookLibrary(prefs)));
}

class BookReaderApp extends StatelessWidget {
  final ReaderStorageService storage;
  final BookLibrary library;

  const BookReaderApp({super.key, required this.storage, required this.library});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'قارئ الكتب',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ReaderPalette.of(ReaderThemeMode.sepia).toThemeData(),
      home: LibraryScreen(library: library, storage: storage),
    );
  }
}
