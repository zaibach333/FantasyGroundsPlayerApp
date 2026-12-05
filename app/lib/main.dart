import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

import 'src/connection.dart';
import 'src/settings.dart';
import 'src/ui/connect_screen.dart';
import 'src/ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await Settings.load();
  runApp(TableLinkApp(link: TableLink(settings)));
}

class TableLinkApp extends StatefulWidget {
  const TableLinkApp({super.key, required this.link});
  final TableLink link;

  @override
  State<TableLinkApp> createState() => _TableLinkAppState();
}

class _TableLinkAppState extends State<TableLinkApp> {
  late bool dark = widget.link.settings.darkMode;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Closing the app frees this device's characters, unless "Stay connected"
    // is on: then it just hangs up, and the next start rejoins the table and
    // takes them back. (If the OS kills the app without warning, the
    // companion frees them after 60 seconds.)
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        widget.link.leaveApp();
        await Future<void>.delayed(const Duration(milliseconds: 200));  // let the message go out
        return AppExitResponse.exit;
      },
      onDetach: widget.link.leaveApp,
      onResume: widget.link.wake,
    );
    widget.link.resume();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness b) => ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF8B2E2E), brightness: b),
        visualDensity: VisualDensity.standard,
        useMaterial3: true,
      );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FGUTableLink',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: ListenableBuilder(
        listenable: widget.link,
        builder: (context, _) => widget.link.inSession
            ? HomeScreen(
                link: widget.link,
                dark: dark,
                onToggleDark: () => setState(() {
                  dark = !dark;
                  widget.link.settings.darkMode = dark;
                }),
              )
            : ConnectScreen(link: widget.link),
      ),
    );
  }
}
