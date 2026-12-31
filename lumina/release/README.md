# Lumina for Plex

A full-screen video client for your [Plex Media Server](https://www.plex.tv), made for
PowerPC G4 and G5 Macs running Mac OS X 10.5. Two looks, chosen in Settings > Appearance >
Skin: **HTPC**, laid out like Plex's own HTPC app, for a Mac connected to a TV, with a remote
or a keyboard; and **Desktop**, laid out like Plex Web, for a Mac with a mouse (a one-button
mouse is enough: every list and row has visible scroll bars and arrows). Your movies, shows
and photos, the Plex online features, and Watch Together with friends on any other Plex app.

![Home](lumina/docs/screenshots/home.png)

- **Browse:** Home (Continue Watching, On Deck, Recently Added and the rest of your
  server's rows), library walls with sort, filter and genres, collections and playlists,
  movie, show, season and episode pages with cast, ratings, extras and trailers, search,
  and every library on every server your account reaches, your own and shared ones.
- **Playback:** your server's transcode, decoded on the Mac (H.264, AltiVec where it helps),
  with a quality suggested for each Mac (the 540p / 2 Mbps range suits G4s), Skip Intro and
  Skip Credits, Up Next with a countdown, burned-in subtitles, audio and subtitle choices
  remembered per show, chapters, skips from 10 seconds up to 10 minutes and beyond, a
  Volume Boost for quiet mixes, and a resume point shared with your other Plex apps.
  Optional: match the display's refresh rate, AC3 passthrough to a receiver (alpha), cinema
  trailers before movies, theme music.
- **Older graphics chips:** Lumina finds out at launch what the Mac's graphics chip can do (Settings >
  About > Graphics). Chips with fragment programs (GeForce FX/6/7, Radeon 9500 and later) turn the decoder's
  picture into colour themselves; older ones (Radeon 7500-9200, GeForce 2 MX/4) get it converted to RGB
  by the processor with AltiVec, in small cache-sized bands, so a 1 GHz TiBook plays 480p smoothly.
  Settings > Video > Video Output forces that path, and Settings > Advanced > Graphics Test measures how
  smoothly Home draws.
- **Plex online:** Watchlist, Discover, Trending, friends' Activity, free Live TV channels,
  Share (a QR code and short link, send to friends, post to your activity), Report Issue,
  and **Watch Together**: start or join a room and play in step with friends on any Plex
  app, pausing and skipping together.
- **Also:** photos and slideshows, Plex Home users with PINs, a screen saver, a windowed
  mode, notices for Watch Together invitations, updates and playback problems (in Lumina,
  or through Growl), and updates through Sparkle (Settings > Updates).
- **Input:** keyboard, remote controls and media keys (the Apple Remote on an iMac G5 is
  supported but untested: alpha), and the mouse (always on in the Desktop skin, optional in
  HTPC).
- **Make it yours:** Settings > Appearance > Arrange Home moves or hides Home's shelves
  (Continue Watching and On Deck are one shelf), Arrange Libraries orders the libraries
  down the side.

The Desktop skin:

| | |
|---|---|
| ![Desktop Home](lumina/docs/screenshots/desktop-home.png) **Home:** shelves of posters, a side rail, a menu and search in the top bar | ![Desktop library](lumina/docs/screenshots/desktop-library.png) **Library walls:** sort, filter, a zoom slider and an A-Z rail |
| ![Desktop show page](lumina/docs/screenshots/desktop-show.png) **Show pages:** the episode, seasons and cast, with tooltips on the buttons | |

The HTPC skin:

| | |
|---|---|
| ![A show](lumina/docs/screenshots/show.png) **Show pages:** seasons, episodes, credits, the stream's details | ![Trending](lumina/docs/screenshots/trending.png) **Trending, Activity, friends:** Plex's online tabs on Home |
| ![Live TV](lumina/docs/screenshots/live.png) **Live TV:** Plex's free channels, what's on now | ![Settings > Updates](lumina/docs/screenshots/updates.png) **Updates:** Lumina checks GitHub and installs new versions |

## Download

Get the latest `Lumina-<version>.zip` from
**[Releases](https://github.com/cmstuberg/Lumina-for-Plex/releases/latest)**, unzip it and
drag Lumina to Applications.

Needs a G4 or G5 Mac with Mac OS X 10.5, a Plex account and a Plex Media Server with
video libraries. There is no G3 / Mac OS X 10.4 version: Plex sends H.264, which is too heavy for a G3. Lumina works best on a graphics card with fragment programs (GeForce FX, 6 and
7, Radeon 9500 and later); older cards use a slower path.

## Setting up

Open Lumina. It shows a four-character code: go to **plex.tv/link** on any computer or
phone, sign in to Plex there and enter it. Lumina then finds your server by itself.
Move with the arrow keys or a remote: Left at the edge of a screen opens the rail of
libraries, Settings and Power, Return selects, and Back goes back.

## Watch Together

On a movie or an episode: **More > Watch Together**, tick the friends to invite (they need
access to that server), then Start. Lumina makes the room, sends the invitations and plays.
To join one you were invited to: **Home > Watch Together** (or the notice that tells you).
Pauses, plays and skips go both ways; if you drift more than 10 seconds apart, Lumina
catches up. A room you started ends when you stop.

## Privacy

Lumina talks to your Plex server, to plex.tv and Plex's other services (signing in, finding
servers, and the online features: Watchlist, Discover, friends, Share, Watch Together, Live
TV), and to GitHub when it checks for updates. No analytics, nothing else. Logs stay on your Mac in
`~/Library/Logs/Lumina`.

## Building

On a PowerPC Mac with Xcode 3.1 (10.5 SDK) and MacPorts' Perl and Python:

    PROFILE=video av/build.sh         # ffmpeg with Lumina's decoders (LGPL)
    tls/build.sh && make -C json-c && make -C sparkle && make -C growl
    make -C lumina/PlexKit && make -C lumina/Star dist     # lumina/Star/build/Lumina-<version>.zip

`make -C lumina/PlexKit test` runs PlexKit's tests against a fake server. Lumina keeps its
own copy of the code it shares with [Sonora for
Plex](https://github.com/cmstuberg/Sonora-for-Plex) (see `lumina/COPIED-FROM-SONORA.md`).

## Licence

Lumina is MIT-licensed (`LICENSE`). It links FFmpeg (LGPL 2.1, as separate libraries
inside the app), curl, OpenSSL, zlib, json-c, Sparkle, Growl and Nayuki's QR code
generator; their licences are in the app under Contents/Resources/Licenses. Plex is a
trademark of Plex, Inc.; Lumina isn't made or endorsed by Plex.
