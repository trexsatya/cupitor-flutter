# Two browser tabs

## Intent

Sometimes the user needs a web page open while another page plays media, for
example an article to read while a YouTube video or podcast keeps going. The
app's main browser holds one page, so opening anything else stops the media.
This design gives the main browser two tabs that are quick to switch between
on a phone. The user can also pause, play and rewind the media in the other
tab without switching to it.

## Goals

- Two full browser tabs. Each tab has its own page, address, back history,
  loading state and PDF view. Every main-browser feature works in either tab.
- Media in the tab that isn't showing keeps playing.
- A floating tab chip switches tabs with one tap from either tab, including
  when the top bar is hidden.
- The chip pauses, plays and rewinds 10 seconds the media in the other tab.
- On Android, headphone buttons and lock-screen controls reach whichever page
  started playing most recently: either tab or the language page.
- Both tabs, and the tab that was showing, come back after a restart.

## Non-goals

- More than two tabs.
- Tabs for the language page (Lookup) or for the other-site pop-ups (dialog2).
- A tab strip or tab overview screen.
- Keeping media playing while the app itself is in the background. Whatever
  happens today when the app leaves the screen keeps happening.
- Controlling players embedded from another site, such as a YouTube player
  inside a blog post. See "Media in the other tab" for the one possible way.

## Anti-goals

These count as failures even if everything else works:

- The hidden tab changes what's on screen: the address bar, spinner, PDF
  overlay, full screen, top bar, tag capture or find bar.
- Switching tabs pauses media, reloads a page, or loses scroll or video
  position.
- After a restart, either tab starts playing sound by itself, including when
  the user first switches to the restored tab.
- A page that is loading in the hidden tab injects scripts into the shown tab,
  or the other way round.

## Current state

- `lib/main.dart`, class `WebViewExampleState`, holds one main browser page in
  `_controller`. It is built by the `_rebuildMainController` closure, which
  registers 18 JavaScript channels and the navigation delegate, and is called
  again for renderer-death recovery (`_recreateAfterRendererDeath`).
- About 110 other places use `_controller`. They fall into these groups:
  - navigation and back
  - find in page
  - page scripts: `_injectJs`, `_injectAdBlocker`, `_injectYouTubeAdBlocker`,
    `_injectSpaHook`, `_injectPageZoom`, `_injectSelectionWatcher`,
    `_injectAppBarGestureDetector`, `_injectRemoteSnippet(Early)`,
    `_injectPdfDetector`, `_detectPdfAndInject`
  - scroll and zoom
  - bookmarks and save page
  - tag capture
  - video note
  - the ↗ button that opens Lookup with the selection
- The page-load callbacks write screen-level fields directly, mostly without
  checking which page called them:
  - `onPageStarted` writes `_urlController.text`, `_currentPdfUrl`,
    `_extractedPdfHtml`, `_isTextView`, `_isShowingOurHtml`,
    `_handledPdfUrls`, the PDF viewer fields, `_prevPageUrl` and
    `_lastStartedUrl`.
  - `onPageFinished` writes `_lastLoadedUrl` and `_historyPageUrl`, and
    restores the scroll position.
  - `onNavigationRequest` handles PDF links.
  - The existing guard is `identical(c, _controller)`. It protects against a
    replaced controller, not against another live page.
- Per-page state fields are `_lastLoadedUrl`, `_historyPageUrl`,
  `_lastStartedUrl`, `_prevPageUrl`, `_currentPdfUrl`, `_extractedPdfHtml`,
  `_isTextView`, `_isShowingOurHtml`, `_isExtractingPdf`, `_handledPdfUrls`,
  `_pdfViewerController`, `_pdfFitZoom`, `_pdfZoomLevel`, `_pdfSelectedText`,
  `_pendingScrollToPage`, `_pendingPdfPage`, `_androidPendingUrls`,
  `_pageLoading`, `_androidFullscreenView` and `_hideAndroidFullscreen`.
- Restart: the app reads the `lastUrl` preference at start. It is written only
  by `_loadUrl` (a typed address) and `_onSpaNavigation`.
- Floating chips: `_ensureFloatingChipsOverlay` draws the Lookup and dialog2
  chips with `_FloatingDraggableChip`, a blue rounded draggable chip with an
  icon, a label and a ×.
- Headphone keys (Android): `MainActivity.kt` runs the media session. The
  session is switched on by `_setMediaSessionActive`, only while the language
  page is on screen. Keys arrive in the `_mediaKeysChannel` handler and go to
  `_dispatchMediaKeyToDialog1` as a `cupitorMediaKey` event.
- `lib/lookup_video_hold.dart` already finds every `video` and `audio`
  element in a page, including same-site frames, and pauses or plays them
  while Lookup is open.

## What was tested

A throwaway Flutter app on an Android 16 emulator, using the same web view
plugin versions (`webview_flutter` 4.13.0, `webview_flutter_android` 4.10.1),
played media in tab B and hid it three ways. The logs are in the shared
session notes, `two-tabs-evidence/probe-*.log`.

| How tab B was hidden | Plain video file | YouTube mobile site |
|---|---|---|
| Kept in an `IndexedStack`, not the shown index | Keeps playing; page reports `visible` | Keeps playing; page reports `visible` |
| Covered by tab A in a `Stack` | Keeps playing | Keeps playing |
| Widget removed, controller kept, as minimized dialogs do today | Pauses; page reports `hidden` | Pauses, and stays paused when shown again |

The tabs therefore stay in the widget tree, the hidden one hidden rather
than removed.

## Approaches considered

1. **Two full tabs (chosen).** Both tabs are complete main-browser pages,
   built by the same setup code. The hidden one stays in the widget tree,
   hidden.
   Both tabs behave the same, which is what the user means by tabs. It is the
   biggest change: every use of `_controller` and every page callback has to
   be checked.
2. **A lighter media tab.** The browser stays as it is, plus one extra page
   with only ad-blocking, links and media controls. It is a smaller change,
   but the second tab lacks Lookup from captions, find, PDF and history, and
   it is awkward when the article is in tab 2. Not chosen.
3. **Reuse the minimize-to-chip layers (dialog2).** The test shows that their
   way of hiding pauses media, and they are dialogs without an address bar.
   Ruled out.

For switching on a phone, the user looked at three mockups: a button in the
top bar, a floating chip, and a bottom tab strip. They chose the **floating
tab chip**.

## Design

### Tab model

A new `BrowserTab` class in its own file (for example `lib/browser_tab.dart`)
holds one page:

- a stable `id`
- its `WebViewController`
- its address text
- every per-page field listed under Current state, including its own
  `PageLoading` and Android full-screen view
- its media state (see below)

`WebViewExampleState` keeps `List<BrowserTab> _tabs` (one or two entries) and
`_activeTab`.

- `_controller` becomes a getter for `_activeTab.controller`. All the
  user-action call sites therefore keep acting on the shown page without
  edits: back, find, bookmarks, save, zoom, eink, tag capture, video note, ↗
  and the toolbar.
- The per-page fields become getters and setters that forward to
  `_activeTab`. The build method, toolbar and PDF overlay keep reading them
  unchanged.

### Rule for page callbacks

Every callback created for a tab belongs to that tab:

- **It writes its own tab's fields**, for example `tab.currentPdfUrl = …`,
  never the forwarding fields, which mean "the shown tab".
- **It passes its own controller to page scripts.** The page-script helpers
  that use `_controller` implicitly take the controller as a parameter, and
  the tab's callbacks pass `c`. Nothing called from a page callback reads the
  `_controller` getter.
- **Screen-level effects happen only when the tab is showing.** That means
  `setState` of the address bar, the spinner, entering full screen, showing
  the top bar, the PDF iframe hand-off, tag capture messages and the link
  long-press sheet. A hidden tab records its state, and the screen shows it
  on switch.
- **Two checks replace `identical(c, _controller)`:**
  - `identical(c, tab.controller)`: the controller hasn't been replaced after
    a renderer death.
  - `identical(tab, _activeTab)`: the tab is showing.

The builder audits all 18 channels and all delegate callbacks against this
rule. The inventory in Current state is the starting list.

### Widget tree

- The main page area is `TabPages` (`lib/tab_pages.dart`): a `Stack` with
  one child per tab, even when there is only one tab. Opening the second tab
  then never re-parents the first page.
- Each child is that tab's `WebViewWidget` plus its own PDF overlay, keyed by
  the tab `id`, so switching or closing the other tab never recreates a page.
  (`IndexedStack` isn't used: its wrappers aren't keyed, so closing the first
  tab would rebuild the second tab's page.)
- A hidden child is laid out but not painted, takes no touches, is left out
  of what screen readers see, and gives up keyboard focus.
- Switching changes `_activeTab` and refreshes the screen-level state from
  it: address bar text, spinner and PDF toggle.
- Switching first closes the find bar and leaves any full-screen video, so
  neither stays tied to the other page.
- Switching also takes the keyboard away from the page being hidden: the
  keyboard closes, the page lets go of its text field
  (`kReleasePageFocusJs`), and on Android the app takes Android's view focus
  back from that page's web view (`releaseWebViewFocus` in
  `MainActivity.kt`). A hidden web view otherwise keeps that focus, and keys
  typed next would reach a page no longer on screen.
- A user action that finishes after an await, such as switching a PDF to its
  text, acts on the tab it started in, even if that tab is hidden by then.

### Opening, switching and closing

- **⋮ menu:**
  - With one tab it shows **New tab**. This creates tab 2, shows it and
    shows the address bar empty. On desktop the bar is focused for typing; on
    Android it is shown for a tap, because the new page's web view takes the
    keyboard as it attaches.
  - With two tabs it shows **Close other tab** instead.
- **Link long-press sheet:** it gains **Open in other tab**. The link loads
  in the other tab, which is created if needed, and the current tab stays on
  screen. If the other tab exists, its page is replaced. The page may start
  playing right away, behind the shown tab. Choosing the link is the user's
  action, so the restart rule under "No sound after a restart" doesn't apply
  to it.
- **Floating tab chip:**
  - It appears while two tabs exist and stands for the tab that isn't
    showing.
  - Tap its label to switch. Drag it to move it.
  - Its × closes that tab. The shown tab can't be closed; switch first.
- **Wide macOS toolbar:** the builder adds New tab, Close other tab and
  switch where they fit, for example the existing shortcut scheme with ⌘T.
  The chip appears on macOS too.
- **Limit:** there are at most two tabs.

### The tab chip

- **Look:** the same as `_FloatingDraggableChip`: primary-colour pill,
  white text, draggable, clamped to the screen.
- **Placement:** it lives in the floating chips overlay with its own default
  slot, so it never starts on top of the Lookup chip.
- **When it shows:** only while the browser screen is on top. Today's chips
  sit in the root overlay above every dialog and screen, but the tab chip
  hides while Lookup, an other-site pop-up or any other screen (EPUB reader,
  history, settings) covers the browser. It reappears when they close or
  minimize. Switching tabs therefore never happens out of sight.
- **Contents:**
  - a tab icon
  - the other tab's site name (host, shortened like the dialog2 chip)
  - **rewind 10 s** and **pause/play**, shown only while the other tab has
    media
  - the ×
- **Width:** the chip is wider than the existing ones, so its width estimate
  for clamping has to cover the extra buttons. Either extend the widget with
  optional action buttons or add a sibling widget.
- **Updates:** it redraws when the other tab's address or media state
  changes.

### Media in the other tab

- **Reporting:** a small page script is injected into every tab page on load,
  next to the other page scripts. It listens in the capture phase for
  `play`, `playing`, `pause`, `ended`, `emptied` and `volumechange` on
  `video` and `audio`, including same-site frames. It posts
  `{hasMedia, playing, title}` over a new JavaScript channel. The tab stores
  this as its media state, held in a `ValueNotifier` so the chip can listen.
- **What counts as media:** only audible media, meaning not muted and volume
  above 0. A muted autoplay loop, a muted ad or a feed preview doesn't count:
  the chip shows no media buttons for it and it never takes headphone
  control. The one exception is media the user muted after it was audible:
  it still counts, so muting a video doesn't make its buttons disappear.
- **Controls:** the script exposes **toggle** and **rewind(seconds)**. Both
  act on the element that played most recently, or on the first media
  element if none has played yet.
- **Shared finder:** it reuses the element finder from
  `lookup_video_hold.dart`. Extract the shared JS so both scripts use one
  copy.
- **Lookup hold:** the media chip must not fight the hold. A chip press is a
  user action, so it clears `__cupLookupHeld` on the element it plays.
- **Limit:** players embedded from another origin can't be reached by page
  JS. The builder may use the existing frame agent or YouTube controls bridge
  (`lib/youtube_controls.dart`, `docs/youtube-controls-bridge.md`) to reach
  embedded YouTube players, but only if it is a small step. Otherwise this
  stays a known limit.

### Headphone and lock-screen controls (Android)

- **Owner:** the app tracks a media owner: the language page, tab 1 or
  tab 2. Ownership moves only when a source starts audible playback, as
  defined under "What counts as media", so muted autoplay on a newly opened
  article doesn't take the controls from a podcast in the other tab. A user
  pausing or muting the owner doesn't move ownership. When the owner's page
  goes away or has no media left, ownership falls back to whichever other
  source is still playing audibly, or to none.
- **Session active:** the media session is on while the owner exists or the
  language page is on screen, as today.
- **Session state:** the title and playing state come from the owner's
  reports. For a tab, the title is the page title and the artist is the host.
- **Keys:**
  - When a tab owns the session, play/pause toggles that tab's media, and
    previous and next rewind and skip 10 seconds.
  - When the language page owns it, keys go to `_dispatchMediaKeyToDialog1`
    unchanged.
- **Code shape:** the owner choice is a pure function, so it can be unit
  tested.

### Restart

- **Saved data:** a new preference `browserTabs` stores
  `{"urls": [...], "active": 0|1}`.
  - Each tab's address is saved when it finishes loading, navigates in
    place (single-page apps) or opens in the PDF view, when an address is
    typed, and when a tab is opened, switched or closed. Saves wait one
    second so a burst writes once, and a pending save is written when the
    app is hidden.
  - A New tab with no address yet isn't saved. If it was the shown tab, the
    other tab comes back shown.
  - When `browserTabs` is missing, startup reads `lastUrl` as tab 1.
  - `lastUrl` is no longer written.
- **On launch:**
  - The shown tab loads its page.
  - The hidden tab is restored lazily. The chip shows its saved site name,
    and its page is created and loaded on the first switch to it. This saves
    memory at launch.
- **No sound after a restart:** a restored page, in either tab and whenever
  it loads, must not start playing until the user acts in that tab, for
  example by pressing play on the page or on the chip.
  - The main browser turns off the web view's "wait for a tap before
    playing" rule (`setMediaPlaybackRequiresUserGesture(false)`) because
    Spotify and many streaming sites need it. So a restored YouTube page
    would otherwise start playing as soon as it loads.
  - **Mechanism (Android):** a restored tab's page is built with the rule
    left at its default, on. The first time the user acts in that tab, the
    rule is turned off as for every other page. Acting means touching its
    page, typing an address into it, choosing Open in other tab for it, or
    pressing play on its chip or a headphone key routed to it. Switching to
    the tab doesn't count.
  - **A page that is itself an audio or video file** plays on load whatever
    the rule says. In a quiet tab, such a page is paused by a short page
    script (`kQuietMediaFileJs`), run as the page starts and again as it
    finishes loading. A play the user starts on the page, or the tab waking,
    ends that hold.
  - A media element a page created while quiet stays locked by the web view
    until the user plays it on the page. The chip never offers play for it,
    because only media that has played audibly counts as the tab's media.
  - **macOS** web views always wait for a tap before playing, so nothing
    extra is needed there.
  - Sites that need the rule off keep working once the user has acted.
  - The same blocking applies to pages reloaded after a renderer death.

### Renderer death

All web views share one renderer process, so a renderer death takes both tabs.
`_recreateAfterRendererDeath` rebuilds every tab's controller:
- at that tab's last loaded address
- in the same order
- with the same tab showing

A lazily restored tab that has no page yet stays that way. Call
`_installRenderGuardSoon()` whenever a tab's web view is created.

### Lookup and the rest of the app

- **Captions to Lookup:** the hold applies to the tab that sent the caption
  (`_holdVideosForLookup(c)` already takes the page). The other tab keeps
  playing.
- **↗, find, bookmarks, save page, zoom, eink, tag capture, video note,
  scroll diagnostics and back:** these act on the shown tab through the
  `_controller` getter.
  - Tag capture and the video-note poller refresh when the tab switches.
  - Page zoom is applied to both tabs when it changes.
- **History:** visits from both tabs go to history.

## Testing

- **Dart unit tests:**
  - the tab list: add, close, switch, at most two, chip label
  - `browserTabs` encoding and decoding, including the fallback from
    `lastUrl` and bad data
  - media-state message parsing
  - the media-owner choice, including muted autoplay not taking ownership
    and a user mute or pause keeping it
- **Widget test for the tab chip** (in the style of
  `test/floating_capture_chip_test.dart`):
  - the label
  - media buttons only with media
  - tapping the label switches
  - × closes
- **JS test for the media scripts** (`test/js/tab_media.test.mjs`: the real
  scripts read out of the Dart file, run with Node against a small fake DOM,
  and in the CI list in `.github/workflows/deploy-android.yml`):
  - reports play and pause
  - toggle and rewind act on the right element
  - same-site frame
  - no media
  - muted autoplay isn't reported as media, and media the user muted is
  - Lookup hold flags are handled
  - a page that is itself an audio or video file is held while its tab is
    quiet, until the user plays it or the tab wakes
- **Widget test for the tab pages** (`test/tab_pages_test.dart`): a page is
  built once across switching, opening and closing; only the shown page
  takes taps; a hidden page is left out of what screen readers see and loses
  keyboard focus.
- **JS test for letting go of focus** (`test/js/browser_tab_focus.test.mjs`).
- **Emulator check** on the Android emulator (Pixel 7, Android 16), with
  screenshots, against the scenarios below.

### Scenarios

1. Given an article in tab 1, when I choose New tab and open a YouTube video,
   then the chip shows the article's site and one tap takes me back to the
   article.
2. Given a video playing in tab 2 and tab 1 showing, when 30 seconds pass,
   then the video is still playing, and the chip shows rewind and pause.
3. Given a video playing in the hidden tab, when I tap pause or rewind on the
   chip, then the video pauses or jumps back 10 seconds, and the shown tab
   doesn't change.
4. Given a page loading in the hidden tab, when it finishes, then the address
   bar, spinner and PDF view still show the shown tab.
5. Given a video link on the article, when I long-press it and choose Open in
   other tab, then it opens in tab 2 and starts playing there, I stay on the
   article, and the chip shows pause.
6. Given two tabs, when I restart the app, then the shown tab reopens its
   page, the chip shows the other tab's site, and nothing plays until I
   switch and press play.
7. Given a video playing in the hidden tab, when I press the headphone
   play/pause key, then that video pauses.
8. Given two tabs, when I tap × on the chip, then the other tab closes and its
   media stops.
9. Given a podcast playing in the hidden tab, when I open an article with a
   muted autoplay video in the shown tab and press the headphone key, then
   the podcast pauses.
10. Given two tabs, when Lookup or another screen covers the browser, then the
    tab chip is hidden, and it comes back when that screen closes.

## Left to the builder

- Whether the per-page forwarding fields are getters and setters or a
  narrower set of call-site edits, as long as the rule for page callbacks
  holds.
- How the chip gets its extra buttons, whether by extending
  `_FloatingDraggableChip` or adding a sibling widget.
- Where New tab and Close other tab sit on the wide macOS toolbar, and any
  shortcut.
- The debounce interval for saving tab addresses.
- Whether reaching embedded YouTube players through the frame agent is a
  small enough step to include.
