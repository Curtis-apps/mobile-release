// Screenshots entry point for `screenshots.driver: entrypoint` (mobile-release).
//
// Build it as the target of the screenshots environment in release.yml:
//
//   environments:
//     screenshots:
//       config: env/screenshots.json
//       target: lib/main_screenshots.dart
//
// The app walks through its store screens on fixed demo data. For each one it writes
// <name>.ready into mobile-release/ in its own storage, waits for the driver's <name>.done, then
// moves on; after the last screen it writes `finished`. Needs the path_provider package.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

// Replace with your app's own screens, built on demo data.
final storeScreens = <String, Widget>{
  '01_dashboard': const Placeholder(),
  '02_sector': const Placeholder(),
};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final markers = await _markerDir();
  runApp(_StoreShots(markers: markers));
}

Future<Directory> _markerDir() async {
  // iOS: Documents (the driver reads the simulator's data container).
  // Android: the app's external files dir (the driver reads it with adb).
  final base = Platform.isAndroid
      ? (await getExternalStorageDirectory())!
      : await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/mobile-release');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  return dir..createSync(recursive: true);
}

class _StoreShots extends StatefulWidget {
  const _StoreShots({required this.markers});

  final Directory markers;

  @override
  State<_StoreShots> createState() => _StoreShotsState();
}

class _StoreShotsState extends State<_StoreShots> {
  final _names = storeScreens.keys.toList();
  var _index = 0;

  @override
  void initState() {
    super.initState();
    _showNext();
  }

  Future<void> _showNext() async {
    if (_index >= _names.length) {
      File('${widget.markers.path}/finished').createSync();
      return;
    }
    final name = _names[_index];
    // Let the frame settle (images, animations) before saying the screen is ready.
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 800));
    File('${widget.markers.path}/$name.ready').createSync();
    final done = File('${widget.markers.path}/$name.done');
    while (!done.existsSync()) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    setState(() => _index++);
    unawaited(_showNext());
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: storeScreens[_names[_index.clamp(0, _names.length - 1)]],
      );
}
