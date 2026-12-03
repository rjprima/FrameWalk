import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../../backend/services/route_manager.dart';
import '../../backend/providers/route_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/route_card.dart';
import '../widgets/route_filter_chips.dart';
import '../widgets/route_search_bar.dart';
import 'route_info_page.dart';

class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  GoogleMapController? _mapController;

  String _query = '';
  String _duration = RouteProvider.anyDuration;
  String _distance = RouteProvider.anyDistance;
  String _scenery = RouteProvider.anyScenery;

  String? _selectedId;

  // Cache custom marker icons by route ID and name.
  final Map<String, BitmapDescriptor> _routeIcons = {};

  // Track icon generation to avoid starting duplicate work.
  final Set<String> _iconsBeingGenerated = {};

  static const LatLng _defaultMapCenter = LatLng(47.655, -122.305);

  // Returns the routes that match the current search and filters.
  List<WalkingRoute> _visibleRoutes(RouteProvider provider) {
    return provider
        .search(
          query: _query,
          duration: _duration,
          distance: _distance,
          scenery: _scenery,
        )
        .where((route) => route.path.isNotEmpty)
        .toList();
  }

  // Creates a custom marker containing the full route name.
  Future<BitmapDescriptor> _routeNameIcon(String routeName) async {
  const markerWidth = 280.0;
  const horizontalPadding = 18.0;
  const verticalPadding = 12.0;
  const pointerHeight = 18.0;

  const textStyle = TextStyle(
    color: Colors.white,
    fontSize: 24,
    fontWeight: FontWeight.bold,
    height: 1.15,
  );

  // Constrain the text to a fixed width so longer names wrap.
  final text = TextPainter(
    text: TextSpan(
      text: routeName,
      style: textStyle,
    ),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
    maxLines: 2,
    ellipsis: null,
  )..layout(
      maxWidth: markerWidth - (horizontalPadding * 2),
    );

  // Calculate marker height based on whether the name wraps.
  final bodyHeight =
      text.height + (verticalPadding * 2);

  final totalHeight = bodyHeight + pointerHeight;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  final body = RRect.fromRectAndRadius(
    Rect.fromLTWH(
      2,
      2,
      markerWidth - 4,
      bodyHeight - 2,
    ),
    const Radius.circular(12),
  );

  // Teal rounded rectangle.
  canvas.drawRRect(
    body,
    Paint()..color = AppTheme.teal,
  );

  // White outline.
  canvas.drawRRect(
    body,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3,
  );

  // Pointer at the bottom.
  canvas.drawPath(
    Path()
      ..moveTo(markerWidth / 2 - 10, bodyHeight - 2)
      ..lineTo(markerWidth / 2, totalHeight)
      ..lineTo(markerWidth / 2 + 10, bodyHeight - 2)
      ..close(),
    Paint()..color = AppTheme.teal,
  );

  // Center the text vertically and horizontally.
  text.paint(
    canvas,
    Offset(
      (markerWidth - text.width) / 2,
      (bodyHeight - text.height) / 2,
    ),
  );

  text.dispose();

  final picture = recorder.endRecording();
  final image = await picture.toImage(
    markerWidth.ceil(),
    totalHeight.ceil(),
  );

  final bytes = await image.toByteData(
    format: ui.ImageByteFormat.png,
  );

  image.dispose();
  picture.dispose();

  if (bytes == null) {
    return BitmapDescriptor.defaultMarker;
  }

  return BitmapDescriptor.bytes(
    bytes.buffer.asUint8List(),
    width: markerWidth / 2,
    height: totalHeight / 2,
  );
}

  // Generates and caches icons for routes that do not have one yet.
  Future<void> _ensureRouteIcons(List<WalkingRoute> routes) async {
    for (final route in routes) {
      final cacheKey = '${route.id}::${route.name}';

      if (_routeIcons.containsKey(cacheKey) ||
          _iconsBeingGenerated.contains(cacheKey)) {
        continue;
      }

      _iconsBeingGenerated.add(cacheKey);

      try {
        final icon = await _routeNameIcon(route.name);

        if (!mounted) return;

        setState(() {
          _routeIcons[cacheKey] = icon;
        });
      } finally {
        _iconsBeingGenerated.remove(cacheKey);
      }
    }
  }

  // Creates one name marker at the beginning of each route.
  Set<Marker> _routeEndpointMarkers(List<WalkingRoute> routes) {
    final markers = <Marker>{};

    for (final route in routes) {
      if (route.path.isEmpty) continue;

      final cacheKey = '${route.id}::${route.name}';
      final icon = _routeIcons[cacheKey];

      // Skip the marker temporarily while its custom icon is generated.
      if (icon == null) continue;

      markers.add(
        Marker(
          markerId: MarkerId('${route.id}-name'),
          position: route.path.first,
          icon: icon,
          anchor: const Offset(0.5, 1.0),
          onTap: () => _selectRoute(route),
        ),
      );
    }

    return markers;
  }

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  void _updateFilters({
    String? query,
    String? duration,
    String? distance,
    String? scenery,
  }) {
    final provider = context.read<RouteProvider>();

    setState(() {
      if (query != null) _query = query;
      if (duration != null) _duration = duration;
      if (distance != null) _distance = distance;
      if (scenery != null) _scenery = scenery;

      // Deselect the route if the new filters exclude it.
      if (!_visibleRoutes(provider).any((r) => r.id == _selectedId)) {
        _selectedId = null;
      }
    });
  }

  Future<void> _selectRoute(WalkingRoute route) async {
    FocusScope.of(context).unfocus();

    setState(() => _selectedId = route.id);

    // Allow the detail card to lay out before fitting the route to the map.
    await WidgetsBinding.instance.endOfFrame;

    if (!mounted) return;

    final points = route.path;
    if (points.isEmpty) return;

    var south = points.first.latitude;
    var north = south;
    var west = points.first.longitude;
    var east = west;

    for (final point in points) {
      if (point.latitude < south) south = point.latitude;
      if (point.latitude > north) north = point.latitude;
      if (point.longitude < west) west = point.longitude;
      if (point.longitude > east) east = point.longitude;
    }

    await _mapController?.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(south, west),
          northeast: LatLng(north, east),
        ),
        44,
      ),
    );
  }

  Future<void> _showRouteList() async {
    FocusScope.of(context).unfocus();

    final chosen = await showModalBottomSheet<WalkingRoute>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: 0.65,
        child: ScaffoldMessenger(
          child: Scaffold(
            backgroundColor: Theme.of(sheetContext).colorScheme.surface,
            body: Consumer<RouteProvider>(
              builder: (context, provider, _) {
                final routes = _visibleRoutes(provider);

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Campus routes (${routes.length})',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close routes',
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(sheetContext),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: routes.isEmpty
                          ? const Center(
                              child: Text(
                                'No routes match your search or filters.',
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              itemCount: routes.length,
                              itemBuilder: (context, index) {
                                final route = routes[index];

                                return RouteCard(
                                  route: route,
                                  onTap: () =>
                                      Navigator.pop(sheetContext, route),
                                  onBookmarkTap: () =>
                                      provider.toggleBookmark(route.id),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );

    if (mounted && chosen != null) {
      RouteInfoPage.open(context, chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Text(
              'FrameWalk',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: RouteSearchBar(
              onChanged: (value) => _updateFilters(query: value),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Center(
              child: RouteFilterChips(
                duration: _duration,
                distance: _distance,
                scenery: _scenery,
                onDurationChanged: (v) => _updateFilters(duration: v),
                onDistanceChanged: (v) => _updateFilters(distance: v),
                onSceneryChanged: (v) => _updateFilters(scenery: v),
              ),
            ),
          ),

          // Map + Browse routes button.
          Expanded(
            child: Consumer<RouteProvider>(
              builder: (context, provider, _) {
                final routes = _visibleRoutes(provider);

                // Generate any missing route-name icons.
                _ensureRouteIcons(routes);

                // Draw only the selected route's outline and bend points.
                final selectedRoutes =
                    routes.where((r) => r.id == _selectedId);

                return Stack(
                  children: [
                    GoogleMap(
                      initialCameraPosition: const CameraPosition(
                        target: _defaultMapCenter,
                        zoom: 15,
                      ),
                      onMapCreated: (controller) {
                        _mapController = controller;
                      },
                      onTap: (_) {
                        FocusScope.of(context).unfocus();
                        setState(() => _selectedId = null);
                      },
                      myLocationEnabled: false,
                      myLocationButtonEnabled: false,
                      mapToolbarEnabled: false,
                      zoomControlsEnabled: true,
                      padding: const EdgeInsets.only(
                        top: 44,
                        bottom: 8,
                      ),
                      polylines: {
                        for (final route in selectedRoutes)
                          Polyline(
                            polylineId: PolylineId(route.id),
                            points: route.path,
                            color: AppTheme.teal,
                            width: 6,
                            zIndex: 2,
                            consumeTapEvents: true,
                            onTap: () => _selectRoute(route),
                          ),
                      },
                      markers: _routeEndpointMarkers(routes),
                      circles: {
                        for (final route in selectedRoutes)
                          for (var i = 1; i < route.path.length - 1; i++)
                            Circle(
                              circleId: CircleId('${route.id}-$i'),
                              center: route.path[i],
                              radius: 7,
                              fillColor: Colors.white,
                              strokeColor: AppTheme.teal,
                              strokeWidth: 2,
                              consumeTapEvents: true,
                              onTap: () => _selectRoute(route),
                            ),
                      },
                    ),
                    Positioned(
                      top: 8,
                      left: 12,
                      child: Material(
                        color: AppTheme.cream,
                        borderRadius: BorderRadius.circular(8),
                        child: TextButton.icon(
                          onPressed: _showRouteList,
                          icon: const Icon(Icons.list, size: 18),
                          label: Text(
                            routes.isEmpty
                                ? 'No matching routes'
                                : 'Browse routes (${routes.length})',
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // Selected-route detail card.
          Consumer<RouteProvider>(
            builder: (context, provider, _) {
              final selected = _visibleRoutes(provider)
                  .where((r) => r.id == _selectedId)
                  .firstOrNull;

              if (selected == null) {
                return const SizedBox.shrink();
              }

              return ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.3,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Column(
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          tooltip: 'Close route details',
                          icon: const Icon(Icons.close),
                          onPressed: () =>
                              setState(() => _selectedId = null),
                        ),
                      ),
                      RouteCard(
                        route: selected,
                        onTap: () =>
                            RouteInfoPage.open(context, selected),
                        onBookmarkTap: () =>
                            provider.toggleBookmark(selected.id),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
