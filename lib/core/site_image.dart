import 'dart:io';

import 'package:flutter/material.dart';

/// Displays either a bundled asset image (`assets/...`) or a local pack file
/// with a graceful Material fallback placeholder.
class SiteImage extends StatelessWidget {
  const SiteImage({
    super.key,
    required this.path,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = BorderRadius.zero,
    this.fallbackIcon = Icons.temple_hindu_outlined,
  });

  final String path;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius borderRadius;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget fallback = Container(
      width: width,
      height: height,
      color: theme.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        fallbackIcon,
        size: 36,
        color: theme.colorScheme.primary,
      ),
    );

    Widget child;
    if (path.isEmpty) {
      child = fallback;
    } else if (path.startsWith('assets/')) {
      child = Image.asset(
        path,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, __, ___) => fallback,
      );
    } else {
      final file = File(path);
      if (file.existsSync()) {
        child = Image.file(
          file,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (_, __, ___) => fallback,
        );
      } else {
        child = fallback;
      }
    }

    if (borderRadius == BorderRadius.zero) return child;
    return ClipRRect(borderRadius: borderRadius, child: child);
  }
}
