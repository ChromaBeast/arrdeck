# Play Store listing (en-IN, default)

The icon is exported from the "Play Store" section of the Figma file (Desktop page). The feature graphic and the 1920x1080 showcase (used on the portfolio) are built from the same rendered screens with `python3 tool/feature_graphics.py /tmp/shots`. The phone screenshots are rendered from the real app with the demo data: run `SHOTS_DIR=/tmp/shots flutter test test/store_shots_test.dart` in `apps/flutter`, then `python3 tool/store_screenshots.py /tmp/shots`. That writes them here and to `apps/flutter/android/fastlane/metadata/android/en-IN/images/phoneScreenshots`. To push them to Play, run the "Deploy to Google Play" workflow by hand with "Listing only" ticked (fastlane lane `listing_images`).

- App icon: `apps/flutter/assets/brand/arrdeck-icon.png` (512x512)
- Feature graphic: `Feature-graphic-1024x500.png` (also copied to the fastlane `featureGraphic.png`)
- Showcase: `Showcase-1920x1080.png`
- Phone screenshots: `Screenshot-1.png` to `Screenshot-7.png` (1080x1920)

## App name (30)

ArrDeck

## Short description (80)

Run your self-hosted media server: downloads, library, calendar and requests.

## Full description (4000)

ArrDeck is a remote control for the media apps you run on your own server. Check progress, browse your library, see what releases next, and handle requests without opening five web pages.

WHAT YOU CAN DO
• Overview: active downloads, total speed, disk space, what is playing and what airs next.
• Queue: everything your download clients are working on, in one list, matched to the show or movie it belongs to. Pause, resume or remove items.
• Library: every series, movie and artist with artwork, completion and size.
• Calendar: upcoming episodes, movie releases and albums.
• Add titles: look up shows, movies and artists and add them to your own library with a quality profile and root folder.
• Prowlarr: health and stats for each configured source, switch them on or off and test them.
• Requests: approve, decline or delete requests, and request new movies and shows.
• Playback: play movies and episodes from your own media server, or control another device that is playing.
• Notifications for grabs, finished downloads and failures, checked in the background.
• Home-screen widget with active downloads, speed and the next release.

WORKS WITH
Sonarr, Radarr, Lidarr, Prowlarr, qBittorrent, SABnzbd, Jellyfin, Jellyseerr and Overseerr. Add as many servers as you like. If one is down, the rest still load.

PRIVATE BY DESIGN
ArrDeck talks only to the servers you add. There is no account, no tracking and no ads. API keys stay in your device's secure storage, and ArrDeck warns you before sending one over plain http to an address outside your home network.

Not set up yet? Tap "Explore with demo data" to try every screen first, then tap "Connect my server" when you are ready.

ArrDeck is a remote control for software you run yourself. It does not host, find or supply any media, and it is not affiliated with the projects listed above.
