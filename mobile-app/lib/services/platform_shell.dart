import 'dart:async';
import 'dart:io';

/// Hasil eksekusi perintah sistem.
class ShellResult {
  const ShellResult(this.exitCode, this.stdout, this.stderr);

  final int exitCode;
  final String stdout;
  final String stderr;

  bool get ok => exitCode == 0;
}

/// Abstraksi eksekusi proses agar mudah diganti saat pengujian.
abstract class ProcessRunner {
  Future<ShellResult> run(
    String executable,
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 10),
  });
}

class SystemProcessRunner implements ProcessRunner {
  const SystemProcessRunner();

  @override
  Future<ShellResult> run(
    String executable,
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      final result = await Process.run(
        executable,
        arguments,
        stdoutEncoding: systemEncoding,
        stderrEncoding: systemEncoding,
        runInShell: false,
      ).timeout(timeout);
      return ShellResult(
        result.exitCode,
        '${result.stdout ?? ''}',
        '${result.stderr ?? ''}',
      );
    } on TimeoutException {
      return const ShellResult(-1, '', 'timeout');
    } on ProcessException catch (e) {
      return ShellResult(-2, '', '${e.message} (${e.errorCode})');
    } catch (e) {
      return ShellResult(-3, '', '$e');
    }
  }
}
