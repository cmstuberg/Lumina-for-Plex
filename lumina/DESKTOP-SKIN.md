# Lumina Desktop skin (plan, 2026-12-28)

User decisions (2026-12-28): **new mouse-first screens** laid out like Plex Web (not the HTPC
screens with a mouse bolted on); **full screen like now** (Settings > Visibility still offers a
window); **everything at once** before the 1.1 release; the HTPC skin stays and is the default
until the user switches (Settings > Skin, restart). Delete never exists. 10.5 only, G4/G5.

## What "like Plex Web" means here (to be confirmed against the user's screenshots)
- A left sidebar that is always open (Home, libraries, Watchlist, Discover, Live TV, More,
  Settings; the user's avatar and name on top), and a top bar with search and the account.
- Pages scroll vertically; Home is a stack of horizontal rows. Rows have left/right buttons
  that appear on hover. Poster cards show a play button and a "..." menu on hover.
- Library pages: a toolbar (sort, filter, view size), a poster grid, an A-Z rail.
- Item pages: poster on the left, title/year/rating/summary/buttons on the right, then
  seasons and episodes as a list with thumbnails, cast, extras.
- Player: a control bar at the bottom (appears on mouse move): play/pause, skip, a scrubber
  you can click, volume-less (the Mac's volume), audio/subtitle/quality menus, a full-screen
  toggle, a close button.

## Constraints that shape the design
- **One-button mouse, no wheel** (user): every scrollable thing needs a draggable scroll bar
  and click-to-page arrows. Right-click menus are never the only way.
- **Keyboard and remote keep working** in the Desktop skin (Tab/arrows move a focus ring).
- **10.5 GeForce rules** (ppc-coreanimation-gpu-rules): no shadows, no rounded clipping
  (masksToBounds with cornerRadius), no group opacity fades, no view churn; keep copied
  CGImage reps; layers pooled for long lists.
- Screenshots on the quad only show what is drawn when a view first appears (no display
  attached); use `shot:` tests for first-appearance states and the Cube for the rest.
- CGBitmapContextCreate(NULL, ...) has no buffer on 10.5: allocate your own.

## Architecture
- `LMSkin` (htpc | desktop) read once at launch from the LMSkin default; LMAppController
  builds either the HTPC views (today's) or the Desktop ones behind the same delegate
  methods (homeOpen:, detailPlay:..., the same LMLibrary/LMArt/LMPlayback calls).
- New classes (Star/): LMDeskShell (sidebar + top bar + content area, owns navigation and
  the back stack), LMDeskHome (rows), LMDeskGrid (library walls), LMDeskItem (movie, show,
  season, episode pages), LMDeskBar (player controls; the video/engine stay LMPlayer's),
  LMDeskControls (buttons, scroll bar, menus, hover tracking: shared by all).
- Everything else (Search, Settings, Share, Watch Together, text entry, notices, update
  dialogs) works in both skins first, then gets Desktop treatment where it matters.

## Slices (each ends with something to try on the Cube)
D1 shell + controls (sidebar, top bar, scroll bar, hover, focus ring) with Home rows.
D2 library grids (toolbar, A-Z, sort/filter) and search.
D3 item pages (movie, show, season, episode, cast, extras) + Watch Together/Share buttons.
D4 player bar (mouse scrubber, menus, full-screen toggle) and the Up Next panel.
D5 the remaining pages in the Desktop style (Settings, online tabs, Live TV, photos, users).
D6 skin switch in Settings, polish, tests, README screenshots, release 1.1 (build 30+).

## Needed from the user
Plex Web screenshots as before (Home, a library, a movie page, a show page, the player,
Settings), in the Lumina-handtest folder on the Cube. The HTPC ones are in
~/ppc-projects/handtest/htpc-ref (ref01-15, pb16-26, st27-39).
