// Uji asap (smoke test) manual untuk klien web API router ZTE.
// Tidak dipakai aplikasi saat berjalan; berguna untuk memverifikasi protokol
// terhadap router sungguhan tanpa mengubah perangkat asli.
//
// Pemakaian (dari root proyek):
//   dart run tool/router_smoke.dart <host> <user> <password> [--block <MAC>]
//
// Dengan --block, aturan untuk MAC uji ditambahkan lalu langsung dihapus
// kembali, dan kebijakan Access Control dipulihkan. Jangan memakai MAC
// perangkat yang sedang Anda pakai untuk mengakses router.

import 'dart:io';

import 'package:lanmonitor/models/router_state.dart';
import 'package:lanmonitor/services/router_client.dart';

Future<void> main(List<String> args) async {
  stdout.encoding = const SystemEncoding();
  final positional = args.where((a) => !a.startsWith('--')).toList();
  final blockIndex = args.indexOf('--block');
  if (positional.length < 3) {
    stderr.writeln(
      'Pemakaian: dart run tool/router_smoke.dart <host> <user> <password> '
      '[--block <MAC>]',
    );
    exitCode = 64;
    return;
  }
  final host = positional[0];
  final username = positional[1];
  final password = positional[2];
  final dummyMac = blockIndex >= 0 && blockIndex + 1 < args.length
      ? args[blockIndex + 1]
      : null;

  final client = ZteRouterClient(baseUri: Uri.parse('http://$host/'));
  try {
    stdout.writeln('Login ke $host sebagai $username...');
    await client.login(username: username, password: password);
    stdout.writeln('Login berhasil.');
    final before = await client.fetchSnapshot();
    _printSnapshot('SEBELUM', before);

    if (dummyMac == null) {
      stdout.writeln('Mode baca saja: tidak ada perubahan konfigurasi.');
      return;
    }
    final normalized = dummyMac.toLowerCase();
    stdout.writeln('\nMenambah blokir uji untuk $normalized...');
    final blocked = await client.blockDevice(normalized, label: 'SmokeTest');
    _printSnapshot('SETELAH BLOKIR', blocked);
    final status = blocked.blockStatusFor(normalized);
    stdout.writeln(
      'Status uji: blocked=${status.isBlocked} '
      'fullyBlocked=${status.isFullyBlocked} '
      '(${status.blockedAps.length}/${status.activeAps.length} SSID aktif)',
    );

    stdout.writeln('\nMembuka blokir uji dan memulihkan kebijakan...');
    final after = await client.unblockDevice(normalized);
    _printSnapshot('SETELAH BUKA BLOKIR', after);
    final leftovers = after.rules.where((r) => r.mac == normalized).length;
    stdout.writeln('Sisa aturan uji: $leftovers');
    if (leftovers != 0 || !status.isFullyBlocked) {
      stderr.writeln('PERINGATAN: verifikasi tidak sesuai harapan.');
      exitCode = 2;
    }
  } on RouterException catch (e) {
    stderr.writeln('Gagal: ${e.message} (jenis: ${e.kind.name})');
    exitCode = 1;
  } finally {
    await client.close();
  }
}

void _printSnapshot(String label, RouterSnapshot snapshot) {
  stdout.writeln('\n[$label]');
  stdout.writeln('  SSID:');
  for (final ap in snapshot.accessPoints) {
    stdout.writeln(
      '    ${ap.id}  ${ap.enabled ? "AKTIF" : "nonaktif"}  '
      '${ap.ssidLabel}  policy=${ap.aclPolicy}',
    );
  }
  stdout.writeln('  Aturan ACL (${snapshot.rules.length}):');
  for (final rule in snapshot.rules) {
    stdout.writeln(
      '    ${rule.instId}  ${rule.mac}  ${rule.interfaceId}  '
      '"${rule.name}"',
    );
  }
}
