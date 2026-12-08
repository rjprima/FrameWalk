# FrameWalk image setup and replacement

All paths below are relative to `frame_walk/`, the folder containing
`pubspec.yaml`. These are bundled presentation assets, separate from user-uploaded
walk photos. They work offline and are shared by committing them to Git.

## Install this update

Copy the contents of the supplied ZIP into `frame_walk/`, merging folders.
It contains four replacements:

- `lib/frontend/screens/landing_page.dart`
- `lib/frontend/screens/map_page.dart`
- `lib/frontend/widgets/route_card.dart`
- `pubspec.yaml`

And three new files:

- `lib/frontend/theme/app_images.dart`
- `lib/frontend/widgets/app_asset_image.dart`
- `assets/images/README.md` (this guide; also keeps the assets folder in Git)

Home, Activity, the theme, and route models need no edits: their existing
RouteCard calls automatically use the standard layout. Both Map card calls
explicitly select `compact: true`.

Run `flutter pub get`, `flutter analyze`, then `flutter run`.
Flutter/Dart were unavailable in the editing environment, so compilation and
visual testing must be done locally.

## Choose images later

Initially all assignments in `lib/frontend/theme/app_images.dart` are `null`.
A light-green area with a photo icon appears instead. Missing or unreadable
images also use that fallback. No temporary photograph or network URL is needed.

1. Copy a real JPG, PNG, or WebP image directly into `assets/images/`.
   Use lowercase filenames with underscores, such as `red_square.jpg`.
2. Open `lib/frontend/theme/app_images.dart` and replace the relevant `null`
   with the quoted asset path. Example:

   ```dart
   static const String? landingBackground = 'assets/images/landing.jpg';
   ```

   For a route, update the existing entry inside `routeImages`:

   ```dart
   '1': 'assets/images/red_square.jpg', // Red Square Walk
   ```

3. Save and fully stop/relaunch the app. Run `flutter pub get` after changing
   `pubspec.yaml`. A fresh run is the simplest way to pick up new asset files.

The `pubspec.yaml` supplied here already registers `assets/images/`.
Keep image files directly in that folder. If you add subfolders, register those
folders separately under `flutter: assets:` as well.

## Current route mapping

| Route ID | Route name | Example filename you can add |
| --- | --- | --- |
| `1` | Red Square Walk | `red_square.jpg` |
| `2` | UW Nature Walk | `uw_nature.jpg` |
| `3` | Waterfront Views | `waterfront.jpg` |
| `map-burke` | Burke Museum Loop | `burke_museum.jpg` |
| `map-quad` | UW Quad Walk | `uw_quad.jpg` |
| `map-drumheller` | Drumheller Fountain Loop | `drumheller.jpg` |

These filenames are examples, not included photos. The same route assignment
appears on Home, Saved Walks, and both Map card locations. Previous-walk history
uses a different card widget and is unchanged.

## Replace or remove an image

- Replace the image file with another using the same filename and extension;
  no Dart change is needed. Fully stop/relaunch the app to refresh cached images.
- If its filename or extension changes, update the path in `app_images.dart`.
  Paths and capitalization must match exactly, including on teammates' devices.
- To return to a placeholder, change the assignment back to `null`.
- For a new route, add its ID and asset path to `routeImages`.

## Cropping and appearance

Use portrait images for the landing background and landscape images for routes.
The same route image is cropped into a banner or square with `BoxFit.cover`.
Keep important subjects near the center and avoid baking text into the photo.
Resize/compress large originals before committing them; keep enough resolution
for a phone display without adding unnecessary app size.

Standard banners are 128 logical pixels tall. Compact thumbnails are 76 by 76.
Very narrow cards or enlarged accessibility text switch to a short 72-pixel
banner to leave room for the text. Sizes are in `route_card.dart`.

`AppAssetImage` has an `alignment` option for changing the crop focal point.
Use `Alignment.topCenter`, for example, on its call in the landing page to favor
the top of that photo. Its default is centered. The landing page's cream gradient
helps preserve the existing dark title and button arrangement; adjust its alpha
values in `landing_page.dart` after checking the chosen photograph on a phone.

## Share with teammates

From `frame_walk/`, stage the implementation files:

```sh
git add lib/frontend/screens/landing_page.dart lib/frontend/screens/map_page.dart lib/frontend/widgets/route_card.dart lib/frontend/widgets/app_asset_image.dart lib/frontend/theme/app_images.dart pubspec.yaml assets/images/README.md
```

When adding the real images, stage each image too, for example:

```sh
git add assets/images/landing.jpg assets/images/red_square.jpg lib/frontend/theme/app_images.dart
git diff --staged
git status
git commit -m "Add bundled landing and route images"
git push
```

Only stage filenames you actually added. Teammates pull the branch, run
`flutter pub get`, and restart the app. No Firebase setup is involved.

## Visual checks before the demo

- Landing: title and both buttons retain their arrangement; both navigate.
- Login and Create Account screens retain their existing backgrounds.
- Home and Saved Walks: banner appears; names, times, distances, and tags fit.
- Map: selected card and Browse Routes sheet both use the compact layout.
- Bookmark: save/unsave still works and its icon remains visible.
- Image fallback: `null` shows a placeholder; try assigning one real image too.
- Check long route names and increased system text size on Android and iOS.
