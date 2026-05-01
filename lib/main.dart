import 'package:flutter/material.dart';

import 'services/settings.dart';
import 'services/sync_engine.dart';
import 'ui/camera_tab.dart';
import 'ui/photos_tab.dart';
import 'ui/readings_tab.dart';
import 'ui/settings_tab.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = Settings();
  await settings.load();
  final engine = SyncEngine(settings);
  engine.start();
  runApp(CountersApp(settings: settings, engine: engine));
}

class CountersApp extends StatelessWidget {
  const CountersApp({super.key, required this.settings, required this.engine});

  final Settings settings;
  final SyncEngine engine;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Counters',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: HomeShell(settings: settings, engine: engine),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.settings, required this.engine});

  final Settings settings;
  final SyncEngine engine;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  final _photosKey = GlobalKey<PhotosTabState>();

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_onSettings);
    widget.engine.addListener(_onEngine);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettings);
    widget.engine.removeListener(_onEngine);
    super.dispose();
  }

  void _onSettings() => setState(() {});
  void _onEngine() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final tabs = <Widget>[
      CameraTab(onCaptured: (_) {
        _photosKey.currentState?.refresh();
        widget.engine.runOnce();
      }),
      PhotosTab(key: _photosKey, engine: widget.engine),
      ReadingsTab(settings: widget.settings),
      SettingsTab(settings: widget.settings, engine: widget.engine),
    ];

    return Scaffold(
      body: SafeArea(child: tabs[_index]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.photo_camera_outlined),
            selectedIcon: Icon(Icons.photo_camera),
            label: 'Камера',
          ),
          NavigationDestination(
            icon: const Icon(Icons.photo_library_outlined),
            selectedIcon: const Icon(Icons.photo_library),
            label: widget.engine.running ? 'Фото•синк' : 'Фото',
          ),
          const NavigationDestination(
            icon: Icon(Icons.list_alt_outlined),
            selectedIcon: Icon(Icons.list_alt),
            label: 'Показания',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Настройки',
          ),
        ],
      ),
    );
  }
}
