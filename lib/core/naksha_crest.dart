import 'package:flutter/material.dart';

/// The shared Naksha gateway mark, bundled for offline use.
class NakshaCrest extends StatelessWidget {
  const NakshaCrest({super.key, this.size = 88});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.18),
      child: Image.asset(
        'assets/brand/naksha-logo-256.png',
        width: size,
        height: size,
        semanticLabel: 'Naksha AI logo',
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}
