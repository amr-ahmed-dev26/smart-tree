// ignore: avoid_web_libraries_in_flutter
import 'dart:convert';
// ignore: deprecated_member_use
import 'dart:html' as html;

/// على الويب: بيحمّل الملف فعلًا (UTF-8 + BOM عشان Excel يقرا العربي صح).
Future<bool> downloadTextFile(String fileName, String content,
    {String mime = 'text/csv'}) async {
  try {
    final bytes = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(content)];
    final blob = html.Blob([bytes], '$mime;charset=utf-8');
    final url = html.Url.createObjectUrlFromBlob(blob);
    final a = html.AnchorElement(href: url)
      ..download = fileName
      ..style.display = 'none';
    html.document.body?.children.add(a);
    a.click();
    a.remove();
    html.Url.revokeObjectUrl(url);
    return true;
  } catch (_) {
    return false;
  }
}