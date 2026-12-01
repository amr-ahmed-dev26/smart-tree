/// بيحوّل DateTime لنص نسبي للـ UI. الـ Backend يبعت DateTime بس.
String timeAgo(DateTime? time, {DateTime? now}) {
  if (time == null) return '—';
  final diff = (now ?? DateTime.now()).difference(time);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) {
    final h = diff.inHours;
    return '$h ${h == 1 ? 'hour' : 'hours'} ago';
  }
  if (diff.inDays == 1) return 'Yesterday';
  return '${diff.inDays} days ago';
}
