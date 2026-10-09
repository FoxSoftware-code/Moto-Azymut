import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:moto_router/l10n/app_localizations.dart';
import 'package:moto_core/moto_core.dart' as core;

import '../ui/ui.dart';

/// Dwa sparkline'y wzdłuż trasy: wysokość (gdy jest raster) i krętość.
class RouteProfileCharts extends StatelessWidget {
  const RouteProfileCharts({
    super.key,
    required this.route,
    this.elevation,
  });

  final core.Route route;
  final core.ElevationSource? elevation;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final curvature = core.curvatureProfile(route.points);
    final elevSamples = elevation == null
        ? null
        : core.elevationSamples(route.points, elevation!);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (elevSamples != null && elevSamples.length >= 2) ...[
          Text(AppLocalizations.of(context).chartElevation, style: text.labelMedium),
          const SizedBox(height: MotoSpace.xs),
          SizedBox(
            height: 56,
            child: _Sparkline(
              samples: [
                for (final s in elevSamples) s.elevationM,
              ],
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: MotoSpace.md),
        ],
        if (curvature.length >= 2) ...[
          Text(AppLocalizations.of(context).chartCurviness, style: text.labelMedium),
          const SizedBox(height: MotoSpace.xs),
          SizedBox(
            height: 56,
            child: _Sparkline(
              samples: [for (final s in curvature) s.twistPct],
              color: context.tokens.hazard,
            ),
          ),
        ],
      ],
    );
  }
}

class _Sparkline extends StatelessWidget {
  const _Sparkline({required this.samples, required this.color});

  final List<double> samples;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _SparklinePainter(samples: samples, color: color),
      child: const SizedBox.expand(),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({required this.samples, required this.color});

  final List<double> samples;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.length < 2) return;
    final min = samples.reduce(math.min);
    final max = samples.reduce(math.max);
    final span = (max - min).abs() < 1 ? 1.0 : max - min;

    final path = Path();
    for (var i = 0; i < samples.length; i++) {
      final x = size.width * i / (samples.length - 1);
      final y = size.height - ((samples[i] - min) / span) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.12));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.samples != samples || oldDelegate.color != color;
}
