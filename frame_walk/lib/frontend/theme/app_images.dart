// Local presentation assets, matched to Firestore route document IDs.
// An unknown route ID returns null and displays the existing placeholder.
class AppImages {
  static const String? landingBackground =
      'assets/images/Landing_Page_Photo.jpg';

  static const Map<String, String?> routeImages = {
    'Fremont Walk': 'assets/images/Fremont_Walk.jpg',
    'Green Lake Walk': 'assets/images/Waterfront_Photo.jpg',
    'Museum Walk': 'assets/images/Burke_Photo.jpg',
    'Portage Bay Walk': 'assets/images/UwNatureRoute_Photo.jpg',
    'Quad Walk': 'assets/images/Quad_Photo.jpg',
    'Red Square and Drumheller Fountain': 'assets/images/Red_Square_Photo.jpg',
  };

  static String? forRoute(String routeId) => routeImages[routeId];
}
