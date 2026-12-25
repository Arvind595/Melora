import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../theme/theme.dart';

class ColumnDatum {
  const ColumnDatum({required this.label, required this.name, required this.value});

  /// Under the column ("’70s") and in full ("1970s").
  final String label, name;
  final int value;
}

/// One series of counts as thin columns on a shared baseline. Every column has
/// its value on top, so there is no axis to read across to, and pressing one
/// goes to what it counts.
class ColumnChart extends StatefulWidget {
  const ColumnChart({required this.data, required this.onSelected, super.key});
  final List<ColumnDatum> data;
  final ValueChanged<int> onSelected;

  @override
  State<ColumnChart> createState() => _ColumnChartState();
}

class _ColumnChartState extends State<ColumnChart> with SingleTickerProviderStateMixin {
  late final _grow = AnimationController(vsync: this, duration: const Duration(milliseconds: 760));
  int? _active;

  static const _plot = 148.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_grow.value > 0) return;
    context.reducedMotion ? _grow.value = 1 : _grow.forward();
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final most = widget.data.fold(1, (m, d) => math.max(m, d.value));
    final count = widget.data.length;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, datum) in widget.data.indexed)
          Expanded(
            child: Semantics(
              button: datum.value > 0,
              label: '${datum.name}: ${plural(datum.value, 'item')}',
              excludeSemantics: true,
              onTap: datum.value > 0 ? () => widget.onSelected(i) : null,
              // The whole slot reacts, not just the painted column.
              child: FocusableActionDetector(
                enabled: datum.value > 0,
                mouseCursor: SystemMouseCursors.click,
                onShowHoverHighlight: (on) => setState(() => _active = on ? i : (_active == i ? null : _active)),
                onShowFocusHighlight: (on) => setState(() => _active = on ? i : (_active == i ? null : _active)),
                actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onSelected(i))},
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: datum.value > 0 ? () => widget.onSelected(i) : null,
                  child: Column(
                    children: [
                      SizedBox(
                        height: _plot + 22,
                        child: AnimatedBuilder(
                          animation: _grow,
                          builder: (context, _) {
                            // Columns rise one after another, left to right.
                            final start = count < 2 ? 0.0 : 0.4 * i / (count - 1);
                            final t = MeloraCurves.enter.transform(((_grow.value - start) / 0.6).clamp(0.0, 1.0));
                            final lit = _active == i;
                            return Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (datum.value > 0)
                                  Opacity(
                                    opacity: t,
                                    child: Text(
                                      '${datum.value}',
                                      maxLines: 1,
                                      style: MeloraText.number.copyWith(
                                        color: lit ? c.ink : c.ink2,
                                        fontWeight: lit ? FontWeight.w700 : null,
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 5),
                                Container(
                                  width: 24,
                                  height: datum.value == 0 ? 0 : math.max(3, (_plot - 8) * datum.value / most) * t,
                                  decoration: BoxDecoration(
                                    color: lit ? Color.lerp(c.chart, c.ink, 0.28) : c.chart,
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      Container(height: 1, color: c.lineStrong.faded(0.6)),
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          datum.label,
                          maxLines: 1,
                          softWrap: false,
                          style: MeloraText.number.copyWith(
                            fontSize: 12,
                            color: _active == i ? c.ink : (datum.value == 0 ? c.ink3.withValues(alpha: 0.6) : c.ink3),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
