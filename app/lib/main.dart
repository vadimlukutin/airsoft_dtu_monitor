import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:airsoft_dtu_monitor_ui_kit/airsoft_dtu_monitor_ui_kit.dart';

import 'src/app/pages/diagnostics/index.dart';
import 'src/data/repositories/repository/dtu_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final package = await PackageInfo.fromPlatform();
  runApp(
    DiagnosticsApp(
      versionLabel: 'Версия ${package.version} · билд ${package.buildNumber}',
    ),
  );
}

class DiagnosticsApp extends StatelessWidget {
  const DiagnosticsApp({super.key, this.versionLabel});

  final String? versionLabel;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'DTU Monitor',
    theme: diagnosticsTheme(),
    home: BlocProvider(
      create: (_) => DiagnosticsController(DtuRepository()),
      child: DiagnosticsWorkbench(versionLabel: versionLabel),
    ),
  );
}
