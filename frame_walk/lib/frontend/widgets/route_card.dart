import 'package:flutter/material.dart';

import '../../backend/services/route_manager.dart';
import '../theme/app_images.dart';
import 'app_asset_image.dart';

// Shared by route cards and the bookmark button on the route details page.
// Bookmarks are updated by the existing callback; feedback is UI-only.
void toggleRouteBookmarkWithFeedback(
  BuildContext context, {
  required bool isBookmarked,
  required VoidCallback onToggle,
}) {
  onToggle();
  if (isBookmarked) return; // Removing a bookmark needs no save confirmation.
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text('Saved to Saved Walks in Activity.'),
        duration: Duration(seconds: 2),
      ),
    );
}

class RouteCard extends StatelessWidget {
  final WalkingRoute route;
  final VoidCallback onTap;
  final VoidCallback onBookmarkTap;
  final bool compact;

  const RouteCard({
    super.key,
    required this.route,
    required this.onTap,
    required this.onBookmarkTap,
    this.compact = false,
  });

  Widget _titleAndBookmark(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            route.name,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        IconButton(
          tooltip: route.isBookmarked ? 'Remove bookmark' : 'Bookmark route',
          onPressed: () => toggleRouteBookmarkWithFeedback(
            context,
            isBookmarked: route.isBookmarked,
            onToggle: onBookmarkTap,
          ),
          icon: Icon(
            route.isBookmarked ? Icons.bookmark : Icons.bookmark_border,
          ),
        ),
      ],
    );
  }

  Widget _details() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Wrap keeps metadata readable in the Map's smaller cards and with
        // larger accessibility text sizes.
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.access_time, size: 16),
                const SizedBox(width: 4),
                Text('${route.estimatedMinutes} min'),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.place_outlined, size: 16),
                const SizedBox(width: 4),
                Text('${route.distanceMiles} mi'),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: route.sceneryTags.map((tag) {
            return Chip(
              label: Text(tag),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _image({required double height, double? width}) {
    return SizedBox(
      height: height,
      width: width ?? double.infinity,
      child: AppAssetImage(assetPath: AppImages.forRoute(route.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      elevation: 1,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Very narrow cards or enlarged text need the full content width.
            final sideThumbnail = compact &&
                constraints.maxWidth >= 320 &&
                MediaQuery.textScalerOf(context).scale(14) <= 20;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!sideThumbnail) _image(height: compact ? 72 : 128),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: sideThumbnail
               ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    route.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _details(),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox.square(
              dimension: 112,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: _image(height: 112, width: 112),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Material(
                      color: Colors.white,
                      borderRadius: const BorderRadius.only(
                        topRight: Radius.circular(12),
                        bottomLeft: Radius.circular(12),
                      ),
                      child: IconButton(
                        tooltip: route.isBookmarked
                            ? 'Remove bookmark'
                            : 'Bookmark route',
                        onPressed: () =>
                            toggleRouteBookmarkWithFeedback(
                          context,
                          isBookmarked: route.isBookmarked,
                          onToggle: onBookmarkTap,
                        ),
                        icon: Icon(
                          route.isBookmarked
                              ? Icons.bookmark
                              : Icons.bookmark_border,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        )
      : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _titleAndBookmark(context),
            _details(),
          ],
        ),
),
              ],
            );
          },
        ),
      ),
    );
  }
}
