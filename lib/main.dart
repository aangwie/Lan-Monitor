import 'package:flutter/widgets.dart';
import 'package:lanmonitor/app.dart';
import 'package:lanmonitor/services/lan_scanner.dart';
import 'package:lanmonitor/services/network_info_service.dart';
import 'package:lanmonitor/services/oui_service.dart';
import 'package:lanmonitor/services/storage_service.dart';
import 'package:lanmonitor/state/monitor_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Basis data vendor MAC (IEEE OUI) dimuat sekali dari asset.
  final oui = await OuiService.loadFromAsset();

  final controller = MonitorController(
    networkInfo: const NetworkInfoService(),
    scanner: LanScanner(oui: oui),
    storage: StorageService.defaultLocation(),
  );

  runApp(LanMonitorApp(controller: controller));
}
