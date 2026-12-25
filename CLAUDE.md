# Pro Remote - UI Polish & Bug Fix Tracker

## Progress

### Batch 1 - Critical Fixes & Layout (DONE)
- [x] 1. Safe URL construction in API (crash prevention) - replaced 9 force-unwrapped URLs
- [x] 2. Adaptive grid columns for iPhone (140pt min on compact, 200pt on regular)
- [x] 3. Enforce dark color scheme (.preferredColorScheme(.dark))
- [x] 4. Port field numeric validation (filters non-digit chars)
- [x] 5. Transport bar disabled states (canTriggerNext/canTriggerPrevious)
- [x] 6. Larger tap targets in presentation list (20pt -> 28pt rows)
- [x] 7. Scrollable playlist section (maxHeight: 200)
- [x] 8. Rounded corners on NotesView thumbnails
- [x] 9. Better slide placeholder (gradient background, larger text)
- [x] 10. Clear test result when host/port changes
- [x] 11. Settings status matches toolbar badge (green/yellow/red)
- [x] 12. Space bar + Return advance slides
- [x] 13. Larger transport bar (36pt, bigger buttons)
- [x] 14. Disconnect clears connectionError and connectionHealthy

### Batch 2 - Visual Polish (DONE)
- [x] 15. Corner radius 4->6 on slide cells for consistency
- [x] 16. Live badge pulse animation (PhaseAnimator glow)
- [x] 17. Better slide counter readability (12pt, brighter)
- [x] 18. Group color indicator size increase (3x12 -> 4x14)
- [x] 19. Slide cell info bar improved spacing (5px padding, 10pt font)
- [x] 20. Selected presentation rounded highlight
- [x] 21. Brighter transport button icons (Color(white: 0.55))
- [x] 22. Notes view CURRENT label colored orange, NEXT label brighter
- [x] 23. Notes view group name label under thumbnails
- [x] 24. Improved empty state in NotesView (ContentUnavailableView)
- [x] 25. Slide cell hover feedback (scale + opacity effect)
- [x] 26. Connection badge shows host on hover tooltip
- [x] 27. Connection badge uses simple dot instead of icon
- [x] 28. Live slide cell gets subtle orange shadow
- [x] LIVE badge in list increased from 7pt to 8pt

### Batch 3 - Accessibility & Interaction (DONE)
- [x] 29. Accessibility labels on all 4 transport buttons
- [x] 30. Accessibility labels on slide cells with group name
- [x] 31. Accessibility label on connection badge with status
- [x] 32. Accessibility traits on live slide cells (.isSelected)
- [x] 33. Accessibility labels + disabled state on companion buttons
- [x] 34. Accessibility hints on slide cells and list items
- [x] 35. Haptic feedback on iOS (UIImpactFeedbackGenerator)
- [x] 36. "Go Live" button in header when viewing non-live presentation
- [x] 37. Presentation list item count header ("N items")
- [x] 38. goToLive() method in ViewModel
- [x] 39. Escape key returns to live presentation
- [x] 40. Accessibility on presentation list items

### Batch 4 - Animation & Transitions (DONE)
- [x] 41. Animated content on presentation switching
- [x] 42. Live slide border animates smoothly (0.3s easeInOut)
- [x] 43. Header bar animates between Go Live / LIVE states
- [x] 44. Connection status badge color animates (0.5s)
- [x] 45. Slide counter uses numericText content transition
- [x] 46. Presentation list selection animates
- [x] 47. Notes view animates on slide changes
- [x] 48. Notes view counter uses numericText transition

### Batch 5 - Additional Polish (DONE)
- [x] 49. Double-connect prevention (isLoading guard)
- [x] 50. Loading indicator in sidebar during connection
- [x] 51. Connect button shows progress, disabled when loading/empty
- [x] 52. WebSocket exponential backoff (3s -> 6s -> 12s -> max 30s)
- [x] 53. Companion buttons disabled when no URL configured
- [x] 54. Error section uses icon + callout font for visibility
- [x] 55. Presentation list section header with item count

### Batch 6 - Remote View & Cross-Device Layout Fixes (DONE)
- [x] 56. New Remote view (RemoteView.swift): large live slide + Previous / back / Next Up / Next Slide, opened from a toolbar button
- [x] 57. Toolbar items moved onto the detail column - on iPadOS, items declared on the NavigationSplitView root never render (Settings/Refresh/badge were unreachable)
- [x] 58. iPhone navigation: rows now reveal the detail column (preferredCompactColumn); previously the slide grid was unreachable
- [x] 59. iPhone portrait: header drops the zoom slider and transport bar goes icon-only via ViewThatFits (detail column had grown wider than the screen)
- [x] 60. Connection badge shows just the dot in portrait iPhone so all toolbar buttons fit
- [x] 61. Remote view: adaptive transport (roomy row / tight row / two rows), preview card sized from available height, clear "not live" state
- [x] 62. macOS Remote sheet min size reduced (720x480) so it fits the 900x600 minimum window
- [x] 63. Accessibility labels on Refresh / Settings toolbar buttons

### Batch 7 - Companion Virtual Stream Deck (DONE)
- [x] 64. Companion section in Settings: host, Satellite port (16622), Test Companion, Open Stream Deck
- [x] 65. CompanionDeck.swift: native client for Companion's Satellite API (registers as a surface; Companion pushes key images/text, app sends press/release)
- [x] 66. StreamDeckView.swift: native 8x4 SwiftUI key grid, press-down/release, haptics, page + connection indicator, auto-reconnect, releases held keys and the surface on close

### Batch 8 - Stream Deck Look & Unservable Presentations (DONE)
- [x] 67. Virtual Stream Deck: flat matte body, plain square keys with a hairline edge, press dim + haptics, one quiet status line (page / connection). (First pass was glossy and skeuomorphic; replaced as it looked over-designed)
- [x] 67b. Toolbar button next to Settings opens the Stream Deck (opens Settings instead if no Companion address is set)
- [x] 68. Companion's baked-in location strip ("1/0/3") cropped off each key by default and the gap filled with colours sampled from the picture's own top/bottom rows (in sRGB - sampling in device RGB tinted them); "Show button numbers" toggle in Settings restores it
- [x] 69. Playlist items whose presentation ProPresenter 404s (e.g. "slides for alaska 1/2") now show their slides, rebuilt from playlist thumbnails, with a "Preview" badge; controls stay disabled until the item is live

### Batch 9 - Mac App Distribution & Documentation (DONE)
- [x] 70. Scripts/build-mac-app.sh: archives a Release macOS build (universal arm64 + x86_64), signs it with the Bethel Church team's development certificate (THW3L89YM6), verifies the signature, zips it with `ditto` to Releases/Pro-Remote-macOS.zip and writes Releases/BUILD-INFO.txt (commit, date, signing). Touches nothing on the Apple Developer account
- [x] 71. Releases/ holds the built Mac app + Releases/README.md (install, first-launch approval, first connection, rebuild)
- [x] 72. README rewritten to match the app: Remote view, Stream Deck / Companion Satellite setup, Preview-only items, Bonjour discovery, keyboard shortcuts table, current architecture table, new troubleshooting entries. Removed the stale claim that NotesView is shown (it is not wired into the UI)

Notes for future work:
- The Mac build is NOT notarized (no Developer ID certificate on the build machine), so a browser-downloaded copy is blocked until approved once (System Settings > Privacy & Security > Open Anyway, or `xattr -dr com.apple.quarantine`). A locally built or git-cloned copy is not quarantined. Notarizing needs a Developer ID Application certificate plus `notarytool` credentials.
- Rebuild Releases/Pro-Remote-macOS.zip with Scripts/build-mac-app.sh whenever the app changes; BUILD-INFO.txt shows which commit the zip came from.

### Batch 10 - ProPresenter Macros Page (DONE)
- [x] 73. MacrosView.swift: ProPresenter macros as a tile grid (macro color accent, action-type icons, search, reload), opened from a lightning-bolt toolbar button next to the Stream Deck button
- [x] 74. Listing is read-only (`GET /v1/macros`). Running (`GET /v1/macro/{uuid}/trigger`) only happens from a tile tap and, by default, an explicit "Run macro?" confirmation; Settings > Macros has a switch to turn the confirmation off. Never trigger macros while testing: they control real lights, audio mixer, cameras and click tracks
- [x] 75. The trigger endpoint has NOT been verified against a live ProPresenter (testing during a live event, by request); a 404 would surface as the "Macro didn't run" alert

### Batch 11 - Removed per-button Companion shortcuts (DONE)
- [x] 76. Removed the older Companion buttons (labelled HTTP-GET shortcuts in the toolbar plus their "..." editor, CompanionButton model, view-model storage and CompanionButtonsView.swift). The Companion Stream Deck replaces them. Items 33 and 53 above refer to the removed feature. The old saved `pp_companionButtons` setting is deleted on launch

### Batch 12 - Mac Look (DONE)
- [x] 77. Mac: presentation name + "N slides · section" now live in the native window title/subtitle; the custom header band is iPad/iPhone only (shared ZoomControl + PresentationStatusBadges in SlideGridChrome.swift feed both)
- [x] 78. Mac toolbar: badges and zoom, then connection, then Refresh/Settings, then Stream Deck/Macros/Remote, each in its own glass group (ToolbarSpacer .fixed). Zoom shows no number and no tick marks on Mac; minimum window width raised to 1000 so every button stays visible
- [x] 79. Mac sidebar: playlist Menu on top + one native sidebar List (replaces the two stacked scroll boxes); orange tint scoped to the list and slider (a root-level tint turned every glass button orange)
- [x] 80. Mac transport bar: native glass buttons (Next is the orange glassProminent) on a material bar
- iPad/iPhone layouts are unchanged by this batch (all Mac-only changes are behind #if os(macOS))

### Batch 13 - Deck Layout, Refresh & Safe Resume (DONE)
- [x] 81. Stream Deck no longer grows out of a corner on open (layout size changes are not animated)
- [x] 82. iPhone Stream Deck: slimmer chassis and, when held upright, the deck is turned on its side (4 columns x 8 rows, each Companion row becomes a column) so keys are about twice as large; iPad and landscape are unchanged
- [x] 83. Mac: "Pop Out" button on the Stream Deck sheet opens it in its own window (`Window` scene id `stream-deck`); the toolbar button brings an existing pop-out forward instead of opening a second copy (two copies would share one Companion surface)
- [x] 84. Toolbar Refresh does a full reload (playlists, items, live + viewed presentation) and also clears the thumbnail cache and refetches every slide picture ignoring the HTTP cache; spins while working, acts as Connect when offline
- [x] 85. Returning from the background (`scenePhase`) reconnects the websocket, refreshes everything and goes to the live slide; opening the app already refreshes via `connect()`
- [x] 86. Input lock: slide triggers (taps, keys, Remote, menu commands) are ignored while resyncing (max 8 s) and for 0.7 s after, and for 0.6 s after the Mac app becomes active, so the tap that opens the app can't fire a slide. Companion deck keys are not affected
- [x] 87. Remote view asks ProPresenter for 1600 px thumbnails (`?quality=`, default is 400 px, max 1920) and shows the small cached one while the large one loads
- [x] 88. iPhone toolbar: the gear is hidden on compact width (the connection badge opens Settings) so Stream Deck, Macros and Remote no longer fall into the "..." overflow menu
- [x] 89. Mac: zoom control keeps its magnifier icons inside the toolbar's glass capsule (padding, brighter icons); the Stream Deck window is never opened or restored at launch
- [x] 90. Follow ProPresenter by playlist *item*, not just presentation: `liveItemUUID` comes from `/v1/playlist/active`, so a presentation that appears twice in a playlist (the announcement loop) highlights only the row that is really live, and clicking the other copy in ProPresenter makes the app follow (checked about once a second)
- [x] 91. The app stays put only when the user deliberately browsed to another item; Go to Active, Escape, or the live item arriving at the row being viewed restores the link. Previously a change of live item always pulled the view along, overriding that choice
- [x] 92. Refresh buttons (toolbar and sidebar) show a still icon that is replaced by the standard spinner while refreshing, instead of a spinning icon
- [x] 93. Next at the last slide of the live item moves the view to the next playlist item without playing it; the following Next plays that item's first slide (`canAdvance` keeps the button enabled for this; keyboard and menu Next behave the same)
- [x] 94. Being on the live item counts as following it (`rejoinLiveIfViewingIt`): an item opened ahead and then started no longer keeps its "browsing" flag, which left the view behind with no live outline once ProPresenter moved on. `isLive` only uses the playlist item id to separate duplicate rows of one presentation

### Batch 14 - Announcement Layer, Click Speed & ProPresenter Focus (DONE)
- [x] 95. Announcement layer indicator: `/v1/status/layers` says whether it is running, `/v1/playlist/active` (`announcements`) which playlist item started it. That row gets a blue TV mark in the sidebar and an "Announcements" capsule sits next to LIVE in the header/toolbar (polled every ~2 s; independent of the live slide)
- [x] 96. Removed the Arrangement Mismatch badge and the sidebar warning triangle. The cue-count check and its fallback to Master remain, silently; the per-slide thumbnail verification was dropped (it fired a burst of image requests at every live-item change)
- [x] 97. Click speed: ProPresenter answers one request at a time and renders thumbnails slowly (about 25 ms at 400 px, over 300 ms at 1600 px), so image loads delayed slide clicks. `ThumbnailLoader` keeps 3 requests in flight and holds new ones for 0.7 s after each trigger; Remote view fetches its large picture (1280 px) only after a second on a slide; triggers use their own URLSession; focus calls are skipped within the live item; Observable properties are only written when they change
- [x] 98. Starting a different item from the app now goes through its *playlist item*, never the library presentation (that was "the song from the lyrics source": no active playlist item, ProPresenter's window on the library entry). `ProPresenterAPI.focusPlaylistItem` focuses the item without triggering (`/v1/playlist/{id}/focus` if another playlist is focused, then `/v1/presentation/next|previous/focus` steps) and only reports success once `/v1/playlist/focused` shows exactly that item index and uuid; then `/v1/presentation/focused/{cue}/trigger` starts it at that cue (cue numbering = the grid's thumbnail index, pin-aware: verified identical to the active-cue route). No opening slide flashes first. The next click waits (`startTask`) until ProPresenter has finished switching, since a trigger sent too early lands on the previous item or is dropped. Without playlist context it falls back to the old library route
- [x] 99. Verified live: reading `/v1/presentation/{uuid}` does NOT move ProPresenter's focus, so browsing in the sidebar (and Next-past-the-end's preview) leaves ProPresenter untouched. Browsed items are not re-read in the background (only the live item is). `/v1/presentation/{uuid}/focus` focuses the LIBRARY entry and `/v1/playlist/{id}/focus` jumps to the playlist's first item, so neither is used
- [x] 100. Nothing live in ProPresenter (`/v1/presentation/active` is `{"presentation":null}`, e.g. before a service or after a clear): the app used to show an empty sidebar. It now shows the playlist/item ProPresenter last had active (else the first playlist) and follows as soon as something goes live

### Batch 15 - Live Follow Latency (DONE)
- [x] 101. The app now listens to ProPresenter's push channel (`StatusStream.swift`, `POST /v1/status/updates` subscribed to `presentation/slide_index`, `playlist/active`, `status/layers`; `timer/system_time` every second doubles as a heartbeat, 6 s of silence re-opens it). A slide run from ProPresenter reaches the grid as it happens, with the cue index already in the message, instead of up to a second later via the poll. The old `WebSocketManager` (a `/v1/status/slide` websocket that carried nothing useful) is removed
- [x] 102. The poll remains as a safety net: every ~5 s while the stream is delivering, back to every second if it goes quiet. `applySlideStatus` / `remapLiveSlide` are shared by poll and stream; the cue->slide mapping is re-run after the presentation on screen changes (a pushed status is not repeated)
- [x] 103. When the live item changes, an already-cached presentation is shown immediately and the real fetch confirms it; overlapping requests to re-read what is live (slide push, item push, refresh) share one run (`fetchActivePresentation` coalesces)
- [x] 104. Own-click echo guard shortened from 1.5 s to 0.5 s, and the active-cue request is sent before the haptic fires (the Taptic engine can take a moment to wake)
- [x] 105. LIVE badge no longer drifts after a rotation: the repeating `PhaseAnimator` pulse also animated the badge's position (a 1.5 s ease over the layout change). `LiveBadge` (SlideGridChrome.swift) draws the glow from a `TimelineView` clock, so no SwiftUI animation exists to pick up layout changes; used in the iPad/iPhone header and the sidebar row
- [x] 106. Edits made in ProPresenter (slides added, removed, reordered) show up without a manual Refresh: the viewed presentation is re-read every few seconds, live or not (reading does not move ProPresenter's focus), the stream's `presentation/current` push triggers an immediate re-read of the live one, and a presentation shown from the cache is revalidated at once instead of trusted. When slides differ, the cache is replaced and every thumbnail refetched (they are addressed by position). Not verified against a real edit


### Batch 16 - Remote View Preloading (DONE)
- [x] 107. Remote view no longer shows a blurry picture after each Next/Previous: the full-size (1280 px) pictures of the next, previous and next-but-one slides are preloaded (`slidesToPreload`, `ThumbnailImage.preload`), one at a time and still only after the 0.7 s quiet period that follows a trigger. A started request is shared and always finished, so moving onto a slide being preloaded doesn't restart it. Full-size pictures have their own 30-picture cache; the wait before fetching one that isn't preloaded went from 1 s to 0.3 s. Checked against a mock ProPresenter (one request at a time, 300 ms per large picture), not a real one

### Batch 17 - Remote View on Mac & Keys (DONE)
- [x] 108. Mac: Remote replaces the main window's content and switches it to native full screen (it was a small sheet); closing it leaves full screen again unless the window already was. The slide card has no width cap on Mac. `RemoteView` takes `onClose` instead of `dismiss`, which would close the window. Supersedes item 62. Full screen, keys and Escape tested on a Mac against a mock ProPresenter
- [x] 109. Arrow keys, Space and Return work in Remote on Mac and iPad: the grid's key handling is now the shared `slideKeys` modifier (ContentView.swift), which also takes focus when its view appears. Escape closes Remote (Done also has the `.cancelAction` shortcut). Arrow keys tested on an iPad simulator against a mock ProPresenter; Escape could not be, since the simulator's UI tests never deliver it to the app

### Batch 18 - Bigger Mac Tiles (DONE)
- [x] 110. Mac zoom goes up to 700 (was 350) and tiles have no 400 pt cap. Above 350 the grid asks ProPresenter for 800 px pictures (`largeTileQuality`), showing the default ones meanwhile. iPad and iPhone are unchanged

### Batch 19 - macOS Sequoia & Screenshots (DONE)
- [x] 111. Mac deployment target is 15.0 (was 26.4; iOS and visionOS are unchanged). The macOS 26-only pieces are behind `#available(macOS 26.0, *)`: toolbar spacers (`MacToolbarGap`), `sharedBackgroundVisibility` (`statusBadgesItem`) and the glass transport buttons (`macTransportStyle`; Sequoia gets bordered / orange borderedProminent). On macOS 27 a before/after window capture of the main screen is pixel-identical. Not run on a real Sequoia Mac: only compiled for it, with the fallback branches forced on under macOS 27. New Mac code must keep to macOS 15 APIs or add a fallback
- [x] 112. README screenshots (`Screenshots/`) of the Mac, iPad and iPhone, taken against a mock ProPresenter with public-domain hymn text, so no real service content is shown
