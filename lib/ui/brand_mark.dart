import 'package:flutter/material.dart';

/// App 的记号：一块影院银幕（圆角长方形，上下两条边向内部微弯）+ 中间的播放芯。
///
/// 和启动器图标同一套几何（512 网格）：上下边是中点内弯的弧，左右是直边，
/// 四角圆角；播放三角用云序那枚圆润的形。用画笔直接画，不依赖图片资源——
/// 任意尺寸都清晰，颜色跟主题走，也不会因为异步解码先空一帧。
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _BrandMarkPainter(color)),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  const _BrandMarkPainter(this.color);

  final Color color;

  // 同 tool/make_app_icon.py 的 512 网格
  static const double _left = 108;
  static const double _top = 141;
  static const double _right = 404;
  static const double _bottom = 383;
  static const double _radius = 30;
  static const double _dip = 7;
  static const double _stroke = 17;
  static const Offset _playCenter = Offset(256, 262);
  static const double _playScale = 0.59;
  // 云序同款圆润播放三角（紧凑版），原始中心 (280, 256)
  static const List<List<Offset>> _playSegments = [
    [Offset(232, 204), Offset(232, 195), Offset(242, 189), Offset(250, 194)],
    [Offset(320, 244), Offset(328, 249), Offset(328, 263), Offset(320, 268)],
    [Offset(250, 318), Offset(242, 323), Offset(232, 317), Offset(232, 308)],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 512;
    canvas.scale(s);

    final frame = Paint()
      ..color = color.withValues(alpha: 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(_screenPath(), frame);

    canvas.drawPath(_playPath(), Paint()..color = color);
  }

  /// 圆角长方形，上下边中点向内部微弯。
  Path _screenPath() {
    final r = _radius;
    return Path()
      ..moveTo(_left + r, _top)
      ..quadraticBezierTo(256, _top + 2 * _dip, _right - r, _top)
      ..quadraticBezierTo(_right, _top, _right, _top + r)
      ..lineTo(_right, _bottom - r)
      ..quadraticBezierTo(_right, _bottom, _right - r, _bottom)
      ..quadraticBezierTo(256, _bottom - 2 * _dip, _left + r, _bottom)
      ..quadraticBezierTo(_left, _bottom, _left, _bottom - r)
      ..lineTo(_left, _top + r)
      ..quadraticBezierTo(_left, _top, _left + r, _top)
      ..close();
  }

  Path _playPath() {
    final path = Path();
    var first = true;
    for (final seg in _playSegments) {
      for (final p in _bezier(seg[0], seg[1], seg[2], seg[3])) {
        final mapped = _map(p);
        if (first) {
          path.moveTo(mapped.dx, mapped.dy);
          first = false;
        } else {
          path.lineTo(mapped.dx, mapped.dy);
        }
      }
    }
    path.close();
    return path;
  }

  Offset _map(Offset p) => Offset(
    (p.dx - 280) * _playScale + _playCenter.dx,
    (p.dy - 256) * _playScale + _playCenter.dy,
  );

  static List<Offset> _bezier(Offset p0, Offset p1, Offset p2, Offset p3) {
    const steps = 16;
    final out = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final mt = 1 - t;
      out.add(
        Offset(
          mt * mt * mt * p0.dx +
              3 * mt * mt * t * p1.dx +
              3 * mt * t * t * p2.dx +
              t * t * t * p3.dx,
          mt * mt * mt * p0.dy +
              3 * mt * mt * t * p1.dy +
              3 * mt * t * t * p2.dy +
              t * t * t * p3.dy,
        ),
      );
    }
    return out;
  }

  @override
  bool shouldRepaint(_BrandMarkPainter old) => old.color != color;
}
