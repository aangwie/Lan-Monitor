import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import '../utils/mac_utils.dart';

/// Basis data OUI (Organizationally Unique Identifier) untuk mengenali vendor
/// dari alamat MAC. Data berasal dari daftar resmi IEEE (assets/oui.json).
class OuiService {
  OuiService._(this._vendors);

  final Map<String, String> _vendors;

  factory OuiService.fromMap(Map<String, String> vendors) =>
      OuiService._(vendors);

  factory OuiService.empty() => OuiService._(const {});

  int get length => _vendors.length;

  static Future<OuiService> loadFromAsset({AssetBundle? bundle}) async {
    final text = await (bundle ?? rootBundle).loadString('assets/oui.json');
    final decoded = jsonDecode(text);
    final vendors = <String, String>{};
    if (decoded is Map) {
      decoded.forEach((key, value) {
        if (key is String && value is String) {
          vendors[key.toUpperCase()] = value;
        }
      });
    }
    return OuiService._(vendors);
  }

  /// Mencari nama vendor untuk [mac] ("AA:BB:CC:DD:EE:FF").
  /// MAC acak/privat (locally administered) tidak dikenali vendornya.
  String? lookup(String? mac) {
    final normalized = normalizeMac(mac);
    if (normalized == null) return null;
    if (isLocallyAdministeredMac(normalized)) return 'MAC Acak / Privat';
    final hex = normalized.replaceAll(':', '');
    if (hex.length >= 7) {
      final v7 = _vendors[hex.substring(0, 7)];
      if (v7 != null) return v7;
    }
    return _vendors[hex.substring(0, 6)];
  }
}
