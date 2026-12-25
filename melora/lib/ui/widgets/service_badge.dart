import 'package:material_ui/material_ui.dart';

import '../../players/services.dart';
import '../theme/theme.dart';

/// A music service as a coloured disc with its initials.
class ServiceBadge extends StatelessWidget {
  const ServiceBadge(this.service, {this.size = 28, super.key});
  final MusicService service;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Color(service.color);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: context.colors.ink.withValues(alpha: 0.14)),
        ),
        child: Text(
          service.short,
          textScaler: TextScaler.noScaling,
          style: archivo(
            size * (service.short.length > 1 ? 0.38 : 0.46),
            weight: 760,
            width: 92,
            height: 1,
            color: inkOn(color),
          ),
        ),
      ),
    );
  }
}
