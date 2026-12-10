import 'package:flutter/material.dart';

/// App 的记号：拱门（隧道口）+ 开口里的播放三角。
///
/// 和启动器图标同一套几何（108 网格）：外拱是上半圆加两条腿，开口开到
/// 底边，播放三角浮在开口里。用画笔直接画，不依赖图片资源——任意尺寸都清晰，
/// 颜色跟主题走，也不会因为异步解码先空一帧。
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

  // 同 tool/make_app_icon.py 的 108 网格
  static const double _left = 27;
  static const double _right = 81;
  static const double _top = 23;
  static const double _bottom = 85;
  static const double _thickness = 10.5;
  static const List<Offset> _play = [
    Offset(43.5, 46),
    Offset(43.5, 75),
    Offset(66, 60.5),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 108;
    canvas.scale(s);

    final half = (_right - _left) / 2;
    final paint = Paint()..color = color;

    Path arch(double inset) {
      final l = _left + inset;
      final r = _right - inset;
      final top = _top + inset;
      final h = (r - l) / 2;
      return Path()
        ..moveTo(l, _bottom)
        ..lineTo(l, top + h)
        ..arcToPoint(
          Offset(r, top + h),
          radius: Radius.circular(h),
          clockwise: true,
        )
        ..lineTo(r, _bottom)
        ..close();
    }

    final shape = Path()
      ..addPath(arch(0), Offset.zero)
      ..addPath(arch(_thickness), Offset.zero)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(shape, paint);

    final play = Path()..addPolygon(_play, true);
    canvas.drawPath(play, paint);
  }

  @override
  bool shouldRepaint(_BrandMarkPainter old) => old.color != color;
}
