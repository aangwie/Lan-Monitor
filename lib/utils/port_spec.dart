/// Utilitas parsing daftar port untuk fitur Port Scanning.
///
/// Format yang diterima: `80`, `80,443,8080`, `1-1024`, atau campuran
/// `22,80,443,8000-8010` (pemisah koma, spasi, titik koma, atau baris baru).
List<int> parsePortSpec(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) {
    throw const FormatException('Daftar port tidak boleh kosong.');
  }
  final tokens = trimmed
      .split(RegExp(r'[\s,;]+'))
      .where((token) => token.isNotEmpty)
      .toList();
  if (tokens.isEmpty) {
    throw const FormatException('Daftar port tidak boleh kosong.');
  }

  final ports = <int>{};
  for (final token in tokens) {
    final dash = token.indexOf('-');
    if (dash >= 0) {
      if (token.indexOf('-', dash + 1) >= 0) {
        throw FormatException('Rentang port tidak valid: "$token".');
      }
      final start = _parsePortNumber(token.substring(0, dash), token);
      final end = _parsePortNumber(token.substring(dash + 1), token);
      if (start > end) {
        throw FormatException(
          'Rentang port terbalik: "$token" (awal harus lebih kecil dari akhir).',
        );
      }
      for (var p = start; p <= end; p++) {
        ports.add(p);
      }
    } else {
      ports.add(_parsePortNumber(token, token));
    }
  }

  final sorted = ports.toList()..sort();
  return sorted;
}

int _parsePortNumber(String raw, String token) {
  final text = raw.trim();
  if (text.isEmpty || !RegExp(r'^\d+$').hasMatch(text)) {
    throw FormatException('Port tidak valid: "$token". Gunakan angka 1–65535.');
  }
  final value = int.tryParse(text);
  if (value == null || value < 1 || value > 65535) {
    throw FormatException(
      'Port di luar rentang 1–65535: "$token".',
    );
  }
  return value;
}

/// Meringkas daftar port menjadi teks pendek, mis. `80, 443, 8080 (+3 lainnya)`.
String summarizePortList(List<int> ports, {int maxVisible = 6}) {
  if (ports.isEmpty) return '-';
  final sorted = [...ports]..sort();
  if (sorted.length <= maxVisible) return sorted.join(', ');
  final visible = sorted.take(maxVisible).join(', ');
  return '$visible (+${sorted.length - maxVisible} lainnya)';
}
