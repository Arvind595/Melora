import 'package:material_ui/material_ui.dart';

import '../app_services.dart';
import 'shell/shell_controller.dart';

/// Makes the app's services and navigation available below it.
class AppScope extends InheritedWidget {
  const AppScope({required this.services, required this.shell, required super.child, super.key});

  final AppServices services;
  final ShellController shell;

  @override
  bool updateShouldNotify(AppScope old) => services != old.services || shell != old.shell;
}

extension AppContext on BuildContext {
  AppScope get _scope => getInheritedWidgetOfExactType<AppScope>()!;
  AppServices get app => _scope.services;
  ShellController get shell => _scope.shell;
}
