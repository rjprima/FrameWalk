# FrameWalk User Guide

## High Level Description
FrameWalk is an app designed to help you find inspiration and never run out of things to photograph, all while taking relaxing walks through your community. Users will be able to explore their surrounding area and find inspiration in their environment through photography prompts along routes/locations around the University of Washington, Seattle, campus.

Whether a user’s list of ideas has met its end or has struggled to even start, lack of inspiration can demotivate, kill consistency, and vice versa. We don’t want users to be stuck wishing they could be more creative and feeling like they need a lucky epiphany instead of a reliable source to offer an aesthetic vision.

Since people have their typical routes around school, work, and their general neighborhood, new places and scenery lie waiting to be discovered. Offering users a new, specific path with curated photo prompts will let them literally see the space through a new lens. As the seasons change, we want users to reflect on a detailed catalog of their exploration and personal perspective along with their ever-changing environment.

## Build Instructions
For now, build instructions are the same as in the developer guides linked in the toplevel README in the repository. Future versions of this user guide would describe how to download the app. If you have already done this setup while reading the developer guide, move on to the next section (How to Use FrameWalk).

## How to Use FrameWalk

### Creating an account/logging in
When you open FrameWalk, you’ll be met with a landing page with the options to create an account or log in. If it’s your first time, you’ll need to create an account. Select “Create Account” and then input a username, email, and password. Usernames and emails must be unique. The system will notify you if you use a username/email that’s already in use and will not create the account. If logging in, select “Log In” and input your email and password. Upon logging in or creating an account, you will be taken to the home page.

### Using the home page
<p float="left">
<img src ="images/home-page-1.png" width="25%"/>
<img height="100" hspace="50">
<img src ="images/home-page-2.png" width="25%"/>
</p>

The home page (image 1) features a search bar at the top with filter chips below it. The search bar can be typed into the search by name. The filter chips can be used to filter routes by duration (0-15 min, 15-30 min, 30+ min), distance (Under 1 mi, 1-2 mi, 2+ mi), and scenery type (Architecture, Nature, Water, Urban). These chips can also be used in combination with each other and in combination with a search query. The only routes that will show are ones that match all of the specifications. These features can be used to find routes that match your preferences.

Each route card is organized with the route name, duration, distance, and scenery tags. Each card has a button in the top right to bookmark it. These cards can be clicked on to view more information about a route (image on the right). These route info pages have a display of the route on a map, a bookmark button in the top right, the route’s duration, distance, and scenery types, the ability to start the route, and the route stops. Each stop can be clicked on to see the photo prompt for that stop. 

### Using the map page
<p float="left">
<img src ="images/map-page-1.png" width="25%"/>
<img height="100" hspace="50">
<img src ="images/map-page-2.png" width="25%"/>
</p>

The map page (image on the left) features the same search bar and filter chips as the home screen. They have the same functionality of filtering what routes are shown, but instead filter what routes display on the map. There is also a button to browse routes, which will show a list of the routes as route cards like in the home screen. 

The map shows the routes with their start and end points labeled. If you click on a start/end point of a route, focus will be moved to the selected route and the route card (same as the home page route cards) for the selected route will be displayed (image on the right). Clicking on this route card will bring you to the same route info view as shown when clicking on a route card from the home page.

### Using the activity page
<p float="left">
<img src ="images/activity-page-1.png" width="25%"/>
<img height="100" hspace="25">
<img src ="images/activity-page-2.png" width="25%"/>
<img height="100" hspace="25">
<img src ="images/activity-page-3.png" width="25%"/>
<img height="100" hspace="25">
<img src ="images/activity-page-4.png" width="25%"/>
<img height="100" hspace="25">
<img src ="images/activity-page-5.png" width="25%"/>
</p>

On the Activity page, the previous walks tab shows routes the user has done at least once, sorted by recency. Clicking on one of these routes will bring up every instance it was completed, sorted by date, showing a preview of any photos associated with each walk. Clicking on one of these instances will show the gallery associated with it, along with a button to add/edit photos. Clicking this button brings you to a page where you can upload photos from the camera roll, edit prompts associated with photos, delete photos, and save.

On the activity page, the saved walks tab shows walks you have saved (image on the right). They are displayed with the same route cards used in the home and map pages. To unbookmark a route, click the bookmark button and the route will no longer show in the Saved Walks tab. These cards are clickable and will show the same route info page as displayed when route cards are clicked from the home or map page.

### Walking a route
<p float="left">
<img src ="images/walking-1.png" width="25%"/>
<img height="100" hspace="25">
<img src ="images/walking-2.png" width="25%"/>
<img height="100" hspace="25">
<img src ="images/walking-3.png" width="25%"/>
</p>

To start a route click the “Start Walk” button on any route info page (from Home, Map, or Activity page route card clicks). You will be asked for location permissions. If permission is denied, location services are off, or only approximate location is allowed, the screen explains why and links to the right settings. If the GPS signal drops mid-walk, the walk keeps going and a banner shows the problem. If testing on an emulator, open the emulator's Extended controls (⋯) > Location and set a point near a stop (for example Red Square, 47.6559, -122.3078), or play back a route.

Upon agreeing to location permissions, you’ll see your location, the route stops, and your route progress. If you reach a stop, a notification will appear at the bottom of the screen with the prompt for the stop and the most recent prompt will display in the "current prompt" box (first two images on the left). If the app is closed and you get to a stop, you'll be sent a push notification with the prompt and a message telling you to open the app. You also can browse the route's stops via the "Browse Stops" button in the top left, which shows stops associated with prompts in the same drop down list as the route info page. You also have buttons to finish the walk or cancel it. Clicking “Finish walk” will show how far you got on the walk (image on the right). 

### Using the account page
<p>
<img src = "images/account-page-1.png" width = "25%"/>
<img height="100" hspace="25">
<img src = "images/account-page-2.png" width = "25%"/>
<img height="100" hspace="25">
<img src = "images/account-page-3.png" width = "25%"/>
</p>

The account page shows account information (username and email), the number of routes completed, the number of photos taken, a button to log out, and a button to edit account (image on the left).

To change your email or password, tap **Edit Account**. Both changes ask for your current password. A new password works right away. For a new email, FrameWalk sends a confirmation link to that address, and your email only changes once you open the link. After that you may be asked to log in again, this time with your new email. Your username can't be changed.

To delete your account, tap **Edit Account**, then **Delete Account** at the bottom of the page. Enter your password to confirm. This permanently deletes your account, uploaded photos, walking and location history, username, email, and statistics, plus the saved routes on that device. It can't be undone. Photos stored on your phone aren't affected. When it's done, you're returned to the landing page. If deletion is interrupted, for example by losing your connection, the Account page shows **Finish deleting your account**. Tap it and enter your password again to finish.

## Filing a Bug Report
If you find an issue while using FrameWalk, contact us via email. Please include the issue you encountered, the expected behavior, and what steps led to your issue if possible. Our emails are listed below:

- Jasmine Trinh - Frontend - jltrinh2@uw.edu
- Jayvion Thaing - Frontend - jvthaing@uw.edu 
- Abigail Schidler - Backend - abbyschi@uw.edu 
- Asma Begum - Backend - abegum@uw.edu 
- Riley Primavera - Devops/Backend - rprima@uw.edu 

If adding a GitHub Issue, please use a descriptive name to describe the issue at a high level. In the body of the issue, include evidence of the issue, how to reproduce the issue, and the buggy vs. expected behavior (if applicable). In the right sidebar, use the appropriate labels. All issues coming from peer review should use the “peer review” label. Other possibly applicable labels are “accessibility”, “bug”, “documentation”, and “enhancement”, which should be used at the reviewer's discretion.



