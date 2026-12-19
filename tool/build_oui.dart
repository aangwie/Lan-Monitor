// Membuat ulang asset OUI (vendor MAC) dari daftar resmi IEEE.
//
// Unduh: https://standards-oui.ieee.org/oui/oui.csv
// Jalankan: dart run tool/build_oui.dart <path/ke/oui.csv> assets/oui.json
import 'dart:convert';
import 'dart:io';

List<String> parseCsvLine(String line) {
  final out = <String>[];
  final buf = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buf.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      out.add(buf.toString());
      buf.clear();
    } else {
      buf.write(ch);
    }
  }
  out.add(buf.toString());
  return out;
}

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln('Pemakaian: dart run tool/build_oui.dart <oui.csv> <keluaran.json>');
    exitCode = 64;
    return;
  }
  final lines = File(args[0]).readAsLinesSync();
  final map = <String, String>{};
  for (var i = 1; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty) continue;
    final cols = parseCsvLine(line);
    if (cols.length < 3) continue;
    final prefix = cols[1].trim().toUpperCase();
    if (!RegExp(r'^[0-9A-F]{6,12}$').hasMatch(prefix)) continue;
    final vendor = cols[2].replaceAll(RegExp(r'\s+'), ' ').trim();
    if (vendor.isEmpty) continue;
    map[prefix] = vendor;
  }
  final sorted = Map.fromEntries(
    map.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
  );
  final outFile = File(args[1]);
  outFile.parent.createSync(recursive: true);
  outFile.writeAsStringSync(jsonEncode(sorted));
  stdout.writeln('${sorted.length} entri OUI ditulis ke ${outFile.path}');
}
