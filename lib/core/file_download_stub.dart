/// غير الويب: مفيش تحميل مباشر، بنرجّع false والشاشة بتنسخ النص للـ clipboard.
Future<bool> downloadTextFile(String fileName, String content,
    {String mime = 'text/csv'}) async =>
    false;