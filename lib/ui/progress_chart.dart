import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Простой линейный график веса по датам (без внешних зависимостей).
class ProgressChart extends StatelessWidget {
  const ProgressChart({super.key, required this.points, this.height = 220});

  final List<(DateTime, double)> points;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _ChartPainter(
          points: points,
          lineColor: Theme.of(context).colorScheme.primary,
          gridColor: Theme.of(context).colorScheme.outlineVariant,
          textColor: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.points,
    required this.lineColor,
    required this.gridColor,
    required this.textColor,
  });

  final List<(DateTime, double)> points;
  final Color lineColor;
  final Color gridColor;
  final Color textColor;

  void _label(Canvas canvas, String text, Offset offset) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: 10, color: textColor)),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  String _shortDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    const leftPad = 36.0;
    const bottomPad = 18.0;
    const topPad = 8.0;
    const rightPad = 8.0;
    final plot = Rect.fromLTRB(
        leftPad, topPad, size.width - rightPad, size.height - bottomPad);

    var minY = points.first.$2;
    var maxY = points.first.$2;
    for (final (_, y) in points) {
      minY = math.min(minY, y);
      maxY = math.max(maxY, y);
    }
    if (maxY - minY < 1) {
      minY -= 1;
      maxY += 1;
    }
    final span = maxY - minY;

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = plot.top + plot.height * i / 3;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      final value = maxY - span * i / 3;
      _label(canvas, value.toStringAsFixed(0), Offset(2, y - 6));
    }

    double xAt(int i) => points.length == 1
        ? plot.center.dx
        : plot.left + plot.width * i / (points.length - 1);
    double yAt(double v) => plot.bottom - plot.height * (v - minY) / span;

    final line = Paint()
      ..color = lineColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final offset = Offset(xAt(i), yAt(points[i].$2));
      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }
    canvas.drawPath(path, line);

    final dot = Paint()..color = lineColor;
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(Offset(xAt(i), yAt(points[i].$2)), 3, dot);
    }

    _label(canvas, _shortDate(points.first.$1),
        Offset(plot.left, plot.bottom + 4));
    if (points.length > 1) {
      final last = _shortDate(points.last.$1);
      _label(canvas, last, Offset(plot.right - last.length * 6, plot.bottom + 4));
    }
  }

  @override
  bool shouldRepaint(_ChartPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.gridColor != gridColor;
}
