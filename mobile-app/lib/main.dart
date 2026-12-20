import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:lanmonitor/app.dart';
import 'package:lanmonitor/services/lan_scanner.dart';
import 'package:lanmonitor/services/native_bridge.dart';
import 'package:lanmonitor/services/network_info_service.dart';
import 'package:lanmonitor/services/oui_service.dart';
import 'package:lanmonitor/services/storage_service.dart';
import 'package:lanmonitor/state/monitor_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Basis data vendor MAC (IEEE OUI) dimuat sekali dari asset.
  final oui = await OuiService.loadFromAsset();

  // Di Android folder data & ekspor diambil dari kode native.
  final dirs = await NativeBridge.appDirs();
  final storage = dirs == null
      ? StorageService.defaultLocation()
      : StorageService(
          Directory(dirs.dataDir),
          exportDirectory: Directory(dirs.exportDir),
        );

  final controller = MonitorController(
    networkInfo: const NetworkInfoService(),
    scanner: LanScanner(oui: oui),
    storage: storage,
  );

  runApp(LanMonitorApp(controller: controller));
}
