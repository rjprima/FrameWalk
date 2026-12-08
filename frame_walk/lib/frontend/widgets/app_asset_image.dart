import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

// Shared by the landing background and route cards. Images are decorative:
// nearby headings already describe the screen or route to screen readers.
class AppAssetImage extends StatelessWidget {
  const AppAssetImage({
    super.key,
    required this.assetPath,
    this.alignment = Alignment.center,
    this.placeholderAlignment = Alignment.center,
    this.placeholderIconSize = 32,
  });

  final String? assetPath;
  final Alignment alignment;
  final Alignment placeholderAlignment;
  final double placeholderIconSize;

  @override
  Widget build(BuildContext context) {
    final path = assetPath;
    final placeholder = ColoredBox(
      color: AppTheme.lightGreen,
      child: Align(
        alignment: placeholderAlignment,
        child: Icon(
          Icons.photo_outlined,
          size: placeholderIconSize,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );

    return ExcludeSemantics(
      child: path == null || path.isEmpty
          ? placeholder
          : Image.asset(
              path,
              width: double.infinity,
              height: double.infinity,
              fit: BoxFit.cover,
              alignment: alignment,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
  }
}
