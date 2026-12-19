/// Pemformat tanggal/waktu & angka untuk tampilan berbahasa Indonesia.
String _two(int n) => n.toString().padLeft(2, '0');

String formatDateTime(DateTime dt) =>
    '${_two(dt.day)}/${_two(dt.month)}/${dt.year} ${_two(dt.hour)}:${_two(dt.minute)}';

String formatClock(DateTime dt) =>
    '${_two(dt.hour)}:${_two(dt.minute)}:${_two(dt.second)}';

String formatDurationShort(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final m = total ~/ 60;
  final s = total % 60;
  return '$m:${_two(s)}';
}

String formatRelative(DateTime time, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final diff = ref.difference(time);
  if (diff.isNegative || diff.inSeconds < 8) return 'baru saja';
  if (diff.inSeconds < 60) return '${diff.inSeconds} dtk lalu';
  if (diff.inMinutes < 60) return '${diff.inMinutes} mnt lalu';
  if (diff.inHours < 24) return '${diff.inHours} jam lalu';
  if (diff.inDays < 7) return '${diff.inDays} hari lalu';
  return formatDateTime(time);
}

/// Escape satu sel CSV (pemisah titik koma, aman untuk Excel).
String csvEscape(String value) {
  final needsQuote =
      value.contains(';') || value.contains('"') || value.contains('\n') || value.contains('\r');
  if (!needsQuote) return value;
  return '"${value.replaceAll('"', '""')}"';
}

String formatUptimeSince(DateTime first, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final diff = ref.difference(first);
  if (diff.inSeconds < 60) return '${diff.inSeconds < 0 ? 0 : diff.inSeconds} dtk';
  if (diff.inMinutes < 60) return '${diff.inMinutes} mnt';
  if (diff.inHours < 24) return '${diff.inHours} jam';
  return '${diff.inDays} hari';
}
