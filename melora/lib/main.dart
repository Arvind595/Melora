import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'app_services.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  LucideIcons.forceCompileTimeTreeShaking();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['Archivo'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  try {
    runApp(MeloraApp(await AppServices.open(arguments)));
  } on Object catch (error, stack) {
    FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack, library: 'melora start'));
    runApp(_CannotStart(error is StateError ? error.message : '$error'));
  }
}

/// The library could not be opened. Nothing is deleted or replaced, so the
/// cause can be fixed and the app started again.
class _CannotStart extends StatelessWidget {
  const _CannotStart(this.reason);
  final String reason;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      backgroundColor: const Color(0xff111017),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                const Text(
                  'Melora couldn’t open your library',
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: Color(0xfff7f3ff),
                  ),
                ),
                const Text(
                  'What you saved is still on this device. Restarting the device often helps. If it doesn’t, this is what went wrong:',
                  style: TextStyle(fontFamily: 'Archivo', fontSize: 15, height: 1.5, color: Color(0xffd1c9dd)),
                ),
                SelectableText(reason, style: const TextStyle(fontSize: 13, height: 1.5, color: Color(0xffaca2bb))),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
