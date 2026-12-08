import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../../backend/services/route_manager.dart';
import '../../models/route_stop.dart';
import '../../backend/providers/route_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/route_card.dart' show toggleRouteBookmarkWithFeedback;
import 'active_walk_page.dart';
import '../widgets/route_stops_list.dart';

class RouteInfoPage extends StatefulWidget {
  const RouteInfoPage({super.key, required this.route});

  final WalkingRoute route;

  /// Opens the info page for [route]. Use this from any screen instead of
  /// building the MaterialPageRoute by hand.
  static Future<void> open(BuildContext context, WalkingRoute route) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => RouteInfoPage(route: route)),
    );
  }

  @override
  State<RouteInfoPage> createState() => _RouteInfoPageState();
}

class _RouteInfoPageState extends State<RouteInfoPage> {
  GoogleMapController? _mapController;

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  // Zoom the map so the whole route is visible (same idea as the Map page).
  Future<void> _fitRoute(List<LatLng> routePoints) async {
    if (routePoints.isEmpty) return;
    // Let the map lay out before animating to bounds.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    var south = routePoints.first.latitude;
    var north = south;
    var west = routePoints.first.longitude;
    var east = west;
    for (final point in routePoints) {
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

  Set<Marker> _buildMarkers(List<RouteStop> stops) {
    return stops.map((stop) {
      return Marker(
        markerId: MarkerId(stop.id),
        position: LatLng(stop.latitude, stop.longitude),
        infoWindow: InfoWindow(title: stop.name, snippet: stop.prompt),
      );
    }).toSet();
  }

  // Same look as the selected route on the Map page.
  Set<Polyline> _buildPolylines(List<LatLng> routePoints) {
    if (routePoints.isEmpty) return {};

    return {
      Polyline(
        polylineId: PolylineId(widget.route.id),
        points: routePoints,
        color: AppTheme.teal,
        width: 6,
      ),
    };
  }

  // White dots at each bend
  Set<Circle> _buildCircles(List<LatLng> routePoints) {
    return {
      for (var i = 1; i < routePoints.length - 1; i++)
        Circle(
          circleId: CircleId('${widget.route.id}-$i'),
          center: routePoints[i],
          radius: 7,
          fillColor: Colors.white,
          strokeColor: AppTheme.teal,
          strokeWidth: 2,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final provider = context.watch<RouteProvider>();

    final currentRoute = provider.byId(widget.route.id);
    final stops = currentRoute?.stops ?? [];
    final routePoints = currentRoute?.path ?? [];

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Route map with back button.
              SizedBox(
                height: 210,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: routePoints.isEmpty
                          ? const Center(child: Text('Route map unavailable'))
                          : GoogleMap(
                              initialCameraPosition: CameraPosition(
                                target: routePoints.first,
                                zoom: 15,
                              ),
                              markers: _buildMarkers(stops),
                              polylines: _buildPolylines(routePoints),
                              circles: _buildCircles(routePoints),
                              zoomControlsEnabled: false,
                              mapToolbarEnabled: false,
                              myLocationButtonEnabled: false,
                              onMapCreated: (controller) {
                                _mapController = controller;
                                _fitRoute(routePoints);
                              },
                            ),
                    ),

                    // Back button.
                    Positioned(
                      top: 8,
                      left: 8,
                      child: IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back),
                        style: IconButton.styleFrom(
                          backgroundColor: colorScheme.surface,
                          foregroundColor: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Route information.
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.route.name,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),

                    const SizedBox(height: 12),

                    // Duration, number of stops, and tags.
                    Row(
                      children: [
                        const Icon(
                          Icons.access_time,
                          color: Colors.grey,
                          size: 20,
                        ),
                        const SizedBox(width: 6),
                        Text('${widget.route.estimatedMinutes} min'),

                        const SizedBox(width: 12),

                        const Icon(
                          Icons.location_on,
                          color: Colors.grey,
                          size: 20,
                        ),
                        const SizedBox(width: 6),
                        Text('${stops.length} stops'),

                        const SizedBox(width: 12),

                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: widget.route.sceneryTags.take(2).map((
                              tag,
                            ) {
                              return Chip(
                                label: Text(tag),
                                visualDensity: VisualDensity.compact,
                              );
                            }).toList(),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 28),

                    // Both actions inherit the app's button shape and sizing.
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => ActiveWalkPage(
                                    route: widget.route,
                                    stops: stops,
                                    routePoints: routePoints,
                                  ),
                                ),
                              ),
                              child: const Text('Start Walk'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Consumer<RouteProvider>(
                              builder: (context, provider, _) {
                                final isBookmarked = provider.isBookmarked(
                                  widget.route.id,
                                );
                                final canSave =
                                    !provider.bookmarksLoading &&
                                    provider.bookmarkError == null &&
                                    provider.byId(widget.route.id) != null;
                                return Tooltip(
                                  message: provider.bookmarksLoading
                                      ? 'Loading saved routes'
                                      : provider.bookmarkError != null
                                      ? 'Saved routes are unavailable'
                                      : isBookmarked
                                      ? 'Remove from Saved Walks'
                                      : 'Save to Saved Walks in Activity',
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppTheme.lightGreen,
                                      foregroundColor:
                                          colorScheme.onSecondaryContainer,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 12,
                                      ),
                                    ),
                                    onPressed: canSave
                                        ? () => toggleRouteBookmarkWithFeedback(
                                            context,
                                            isBookmarked: isBookmarked,
                                            onToggle: () =>
                                                provider.toggleBookmark(
                                                  widget.route.id,
                                                ),
                                          )
                                        : null,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            isBookmarked
                                                ? 'Saved'
                                                : 'Save Route',
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Icon(
                                          isBookmarked
                                              ? Icons.bookmark
                                              : Icons.bookmark_border,
                                          size: 20,
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 32),

                    Text(
                      'Route Stops and Prompts',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),

                    const SizedBox(height: 12),

                    RouteStopsList<RouteStop>(
                      stops: stops,
                      stopName: (stop) => stop.name,
                      stopPrompt: (stop) => stop.prompt,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
