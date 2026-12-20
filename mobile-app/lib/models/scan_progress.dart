enum ScanPhase {
  sweeping('Memindai alamat jaringan'),
  identifying('Mengidentifikasi perangkat'),
  scanningPorts('Memeriksa port & layanan'),
  finishing('Menyelesaikan pemindaian');

  const ScanPhase(this.defaultLabel);

  final String defaultLabel;
}

/// Kemajuan pemindaian yang sedang berjalan.
class ScanProgress {
  const ScanProgress({
    required this.phase,
    this.done = 0,
    this.total = 0,
    String? message,
  }) : message = message ?? '';

  final ScanPhase phase;
  final int done;
  final int total;
  final String message;

  double? get fraction => total > 0 ? (done / total).clamp(0.0, 1.0) : null;

  String get label => message.isNotEmpty ? message : phase.defaultLabel;
}
