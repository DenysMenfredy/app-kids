import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// A child's avatar: a round smiling face in the colour the family chose.
/// All positions scale from the 150px reference design.
///
/// It is not Lelê; the bear is `LeleMascot`.
class AvatarFace extends StatelessWidget {
  const AvatarFace({
    super.key,
    required this.size,
    required this.color,
    required this.mouthColor,
  });

  final double size;
  final Color color;
  final Color mouthColor;

  @override
  Widget build(BuildContext context) {
    final s = size / 150;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          _eye(left: 36 * s, s: s),
          _eye(right: 36 * s, s: s),
          Positioned(
            top: 92 * s,
            left: 57 * s,
            child: Container(
              width: 36 * s,
              height: 18 * s,
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: mouthColor, width: 4 * s),
                  right: BorderSide(color: mouthColor, width: 4 * s),
                  bottom: BorderSide(color: mouthColor, width: 4 * s),
                ),
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(36 * s),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _eye({double? left, double? right, required double s}) {
    return Positioned(
      top: 48 * s,
      left: left,
      right: right,
      child: Container(
        width: 26 * s,
        height: 26 * s,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
        child: Container(
          width: 12 * s,
          height: 12 * s,
          decoration: const BoxDecoration(
            color: AppColors.textDark,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
