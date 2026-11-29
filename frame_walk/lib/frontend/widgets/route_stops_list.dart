
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

// A list of a route's stops as a drop down menu displaying the stop's prompt when clicked
// To be used in active_walk_page.dart and route_info_page.dart
class RouteStopsList<T> extends StatelessWidget {
  const RouteStopsList({
    super.key,
    required this.stops,
    required this.stopName,
    required this.stopPrompt,
  });

  final List<T> stops;
  final String Function(T) stopName;
  final String Function(T) stopPrompt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
        for (var index = 0; index < stops.length; index++)
          Padding(
            padding: EdgeInsets.only(
              bottom: index == stops.length - 1 ? 0 : 12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: theme.colorScheme.primary,
                  child: Text(
                    '${index + 1}',
                    style: TextStyle(
                      color: theme.colorScheme.onPrimary,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Card(
                    elevation: 2,
                    color: AppTheme.lightGreen,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ExpansionTile(
                      title: Text(
                        stopName(stops[index]),
                        style: const TextStyle(fontSize: 14),
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(
                        16,
                        0,
                        16,
                        16,
                      ),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                const TextSpan(
                                  text: 'PROMPT: ',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                TextSpan(
                                  text: stopPrompt(stops[index]),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}