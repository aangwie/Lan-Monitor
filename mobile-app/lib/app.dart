import 'package:lanmonitor/state/monitor_controller.dart';
import 'package:lanmonitor/ui/home_page.dart';
import 'package:lanmonitor/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

class LanMonitorApp extends StatefulWidget {
  const LanMonitorApp({super.key, required this.controller});

  final MonitorController controller;

  @override
  State<LanMonitorApp> createState() => _LanMonitorAppState();
}

class _LanMonitorAppState extends State<LanMonitorApp> {
  ThemeMode _themeMode = ThemeMode.dark;

  void _toggleTheme() {
    setState(() {
      _themeMode =
          _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LAN Monitor',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: _themeMode,
      home: HomePage(
        controller: widget.controller,
        themeMode: _themeMode,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}
