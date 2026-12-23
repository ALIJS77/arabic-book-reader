import 'dart:convert';
import 'dart:io';

/// Build number and repo are injected by the GitHub build:
///   --dart-define=APP_BUILD=<run number> --dart-define=UPDATE_REPO=<owner/repo>
const int appBuild = int.fromEnvironment('APP_BUILD', defaultValue: 0);
const String updateRepo = String.fromEnvironment('UPDATE_REPO', defaultValue: 'ALIJS77/arabic-book-reader');

class AppUpdate {
  final int build;
  final String apkUrl;
  final String pageUrl;
  final String notes;
  const AppUpdate({required this.build, required this.apkUrl, required this.pageUrl, required this.notes});
}

class UpdateCheckResult {
  final AppUpdate? update; // null = already up to date
  final String? error;
  const UpdateCheckResult({this.update, this.error});
}

/// Looks at the repo's GitHub Releases for a newer `app-vN` than this build.
/// Works without a password only when the repository is public.
class UpdateService {
  /// `github.com/<repo>/releases/latest` redirects to the newest release's tag;
  /// the APK of a release is at a fixed address.
  static Future<UpdateCheckResult?> _latestFromPage(HttpClient client) async {
    try {
      final req = await client.headUrl(Uri.parse('https://github.com/$updateRepo/releases/latest'));
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'arabic-book-reader');
      final res = await req.close().timeout(const Duration(seconds: 15));
      await res.drain<void>();
      final loc = res.headers.value(HttpHeaders.locationHeader) ?? '';
      final m = RegExp(r'/releases/tag/app-v(\d+)$').firstMatch(loc);
      if (m == null) return null;
      final build = int.parse(m.group(1)!);
      if (build <= appBuild) return const UpdateCheckResult();
      return UpdateCheckResult(
        update: AppUpdate(
          build: build,
          apkUrl: 'https://github.com/$updateRepo/releases/download/app-v$build/app-release.apk',
          pageUrl: 'https://github.com/$updateRepo/releases/tag/app-v$build',
          notes: '',
        ),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<UpdateCheckResult> check() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$updateRepo/releases?per_page=30'));
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'arabic-book-reader');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404) {
        return const UpdateCheckResult(error: 'المستودع خاص أو غير موجود، فلا يمكن التحقق من التحديثات.');
      }
      if (res.statusCode != 200) {
        // The API allows 60 anonymous requests an hour per network (403/429
        // when used up); the public releases page has no such limit.
        final viaPage = await _latestFromPage(client);
        if (viaPage != null) return viaPage;
        return UpdateCheckResult(error: 'تعذر التحقق (رمز ${res.statusCode}).');
      }
      AppUpdate? best;
      for (final r in (jsonDecode(body) as List).whereType<Map>()) {
        final tag = (r['tag_name'] ?? '').toString();
        final m = RegExp(r'^app-v(\d+)$').firstMatch(tag);
        if (m == null || r['draft'] == true) continue;
        final build = int.parse(m.group(1)!);
        if (build <= appBuild || (best != null && build <= best.build)) continue;
        final assets = (r['assets'] as List? ?? const []).whereType<Map>();
        final apk = assets.where((a) => (a['name'] ?? '').toString().endsWith('.apk'));
        if (apk.isEmpty) continue;
        best = AppUpdate(
          build: build,
          apkUrl: apk.first['browser_download_url'].toString(),
          pageUrl: (r['html_url'] ?? '').toString(),
          notes: (r['body'] ?? '').toString(),
        );
      }
      return UpdateCheckResult(update: best);
    } catch (_) {
      return const UpdateCheckResult(error: 'لا يوجد اتصال بالإنترنت.');
    } finally {
      client.close(force: true);
    }
  }
}
