# How to Create a New Route with route_creator.dart

## What it is

this tool is for developers as a quick script to create, update, or replace a route by name
with a very specificly formatted .kml file. It is fragile.

## What it is not

it is not for public user use and it is not for managing all routes. If a route must be deleted, it should be deleted from 
the database itself (at the moment).

## Command to Use

you must be in the /frame_walk directory

### for Windows 
run `flutter run -t tools/route_creator.dart -d windows -a "<path>"`

### for MacOs
run `flutter run -t tools/route_creator.dart -d macos -a "<path>"`

## Proper Input

as stated above input must be in a specific format. To generate a new route .kml file, follow the instructions below.

1. Go to [My Maps](https://mymaps.google.com).

2. Create a new map, or reuse an existing one.

3. Think ahead of time where you want your stops and the start/end to be, they must all be placed sequentially as you would visit them.

4. Use the "Add marker" tool to place a marker at each stop in the order you visit them.

5. Use the "Draw a line" tool to create a path. Start by clicking on your start location, then click on each marker as you would visit them. You must end at a marker. When you are approaching the last marker, click it twice instead of once to complete the line.

6. Rename "Untitled Layer" to whatever route name you desire (NOT the "Untitled map" field).

7. Verify your MyMaps map has exactly one layer, all markers should be labeled as Point # and in sequential order followed by a single element called line.

8. Click on each marker and add a description in the following format (without quotations): "stop_name;;stop_id;;prompt". the prompt part can be omitted and will be replaced with the empty string should it be desired to choose at runtime. specifically use ;; as a delimiter as shown. spaces are fine, but do not add as starting or trailing.

9. Select your Line element. There will be dots at halfway points between each marker. Drag these to create a navigateable path for your route. The order in which you create these parts does not matter.

10. In the description of your Line element, using the previous delimiter of ";;", provide a list of tags you wish for this route to have

11. Finally, click the 3 dots next to the only layer you created and click "Export to KML/KMZ". Then check the last box to export as .kml and click download. You should now have a fully formed well defined input route!