# Desktop: making the app feel native with a mouse and keyboard

> **Status (2026-12-01):** K0, K1 and K2 done on Linux (§8): the hand cursor and the §4 looks on every clickable thing, no ripple on desktop, our own desktop rail. The owner tried the AppImage (`v2.0.0-68-g30a6a0b`, installed on this PC and the laptop) and OK'd the looks; the genre chips' hover was fixed after (§8.2). **Windows is deferred** (§8.3): the owner has no Windows PC at the moment, maybe from 2026-12-02. **Next: K3.** Tick each box as it's done, with the date. **Read this before changing hover, cursors, clicks, scrolling, shortcuts or the window on Linux and Windows.**

The goal: **on Linux and Windows, Cinemakom feels like a desktop app, not a phone app in a window.** Everything you can click shows the hand pointer and reacts to hover. A click doesn't throw a phone ripple. Rows of posters scroll with a mouse. The keyboard shortcuts are the ones browsers and desktop apps use. On a wide monitor, lines of text don't run across the whole screen. The window opens where you left it.

The layout already adapts (bottom bar, then rail, then extended rail; two columns on Details). This plan is about **input and states**, not about rearranging screens.

**Out of scope:** the TV UI (`lib/tv`, its own focus rules in docs/TV.md) and phones. Phones keep their ripples and touch gestures. Hover only exists for a mouse, so nothing changes on a phone, but every change is still checked on the phone screenshots.

## 1. What the owner saw (2026-11-30, this PC and the Omarchy laptop, AppImage)

1. **Clickable things don't change the cursor into a pointer.**
2. **The hover states "look ugly all around".**
3. (Fixed the same day, `7dc8cf9`: the Home hero's Play and Favorite faded with the banner text. Now only the text fades.)

What the code shows (2026-11-30):
- **Cursor.** The hero banner and its bulb pager are bare `GestureDetector`s: no cursor at all. Material buttons and `InkWell` (posters, rows) should already ask for the click cursor, so where they don't on the owner's machines, the cause is still to be found (K0). Possibly Linux/Wayland: the laptop runs Hyprland.
- **Hover is Material's default everywhere.** `hoverColor` is a flat 8% cream wash (`marquee_theme.dart`), painted over the whole box. On a poster that includes the title and caption under it. A click adds an `InkRipple`. DESIGN.md never says what hover or press looks like, so each component gets whatever Material gives it.
- **Rows don't scroll with a mouse.** Horizontal rows (`MediaRow`, the Continue row, credits, season chips) scroll only with Shift+wheel, a trackpad or the keyboard. A mouse drag does nothing (only the hero carousel turns it on).
- **No desktop habits outside the player.** The mouse's back button does nothing. There are no shortcuts for Search, Back or the tabs, and no right-click.
- **Wide windows.** The synopsis, the episode list, Settings and Downloads stretch to the window's width.
- **The window** opens at whatever size the system gives it and doesn't remember anything.

## 2. The owner's decisions (2026-11-30)

Asked one by one:
1. **Poster hover: a ring and a gold title.** A 2 px `velvetStrong` ring around the poster image and the title in `bulb`. The keyboard focus ring stays the 2 px `bulb` ring, so hover and focus never look alike.
2. **Clicks on desktop: no ripple, a press state.** Desktop has no ripple. While it's held down, a control shows a slightly deeper version of its hover colour. Phones keep the ripple.
3. **Scrolling rows: arrows on hover, plus drag.** While the mouse is over a row, round ‹ › buttons appear at its edges and move it one page of posters. The mouse can drag a row too. Shift+wheel and trackpads keep working. **The plain wheel still scrolls the page**, so scrolling down never gets stuck in a row.
4. **Right-click menus: in this plan, last** (K5). Posters get Open / Play / Favorite / Download; episodes get Play / Download.
5. **Keyboard: the standard set.** Ctrl+F and `/` open Search. Esc, Alt+← and the mouse's back button go back. Ctrl+1–5 switch tabs. F5 and Ctrl+R retry a failed page. The player's own keys stay as they are.
6. **Wide windows: cap the parts you read.** Poster rows and grids keep the full width, so a bigger screen shows more posters. The synopsis is capped at about 70 characters a line. The episode list, Settings, Downloads and the Activity log are capped at about 900 dp, start-aligned.
7. **The window: remember it, with a minimum size.** It remembers its size, position and maximised state between runs, falling back to a centred default when that monitor is gone. The minimum is about 800 × 560 dp. The system title bar stays.
8. **Windows: checked after each step.** CI's Windows tests run at the end of each step, and K2, K3 and K5 are also tried by hand on Windows. *(2026-12-01: deferred until the owner has a Windows PC; the checks wait in §8.3 and are done together.)*
9. **Sign-off: screenshots first.** K1 styles a few components and shows the owner hover and press screenshots (Linux, English and Arabic). K2 rolls the states out to every screen only after the owner's OK.

## 3. The rules (what must always be true)

1. **Everything clickable shows the click cursor** (`SystemMouseCursors.click`) on desktop, and nothing that isn't clickable does. Text fields show the text cursor. A test checks it (§6).
2. **Every clickable thing has four looks:** normal, hovered, pressed and keyboard-focused, all defined in DESIGN.md (§4). Hovered and focused never look the same.
3. **No ripples on desktop.** `splashFactory` is `NoSplash` on Linux and Windows; phones keep `InkRipple`.
4. **Hover only changes colours and borders.** It never changes a size or causes a relayout, and only the hovered widget rebuilds. No shadows, blur, gradients or scaling (DESIGN.md §6). Scrolling stays within the frame budget.
5. **The focus ring is for the keyboard.** It shows only in keyboard mode (`FocusManager.highlightMode` is traditional), never after a mouse click.
6. **One clickable widget.** Cards and rows use the shared `Pressable` (§5.1), not a bare `GestureDetector` or `InkWell`. Buttons, chips and the nav get their states from the theme.
7. **RTL works.** The row arrows swap sides in Arabic, ‹ always moves towards the start, and Alt+← is still Back.
8. **Nothing in `lib/tv`, and no `isTv` branches.** The TV has its own focus look (docs/TV.md).

## 4. The states (to write into DESIGN.md §5 in K1)

A first proposal, to settle with the owner's screenshots in K1. It only uses colours already in DESIGN.md §1, plus `bulbDeep` for a held Play. What was built, with the rows, chips, segments and credits it also covers, is in DESIGN.md §5.

| Component | Hovered | Pressed | Keyboard focus |
|---|---|---|---|
| Poster card | 2 px `velvetStrong` ring on the image, title in `bulb` (decision 1) | ring in `dust` | 2 px `bulb` ring (as today) |
| Filled button (Play) | `bulbBright` | `bulbDeep` (`#DCA53A`, new) | 2 px `cream` ring outside the pill |
| Outlined button / chip | border `cream`, fill `booth` | fill `boothRaised` | 2 px `bulb` ring |
| Icon button (Favorite, back) | fill `boothRaised` | fill `velvet` | 2 px `bulb` ring |
| Text button ("See all") | `bulbBright`, underline | `bulb` | 2 px `bulb` ring |
| List row (Settings, Downloads, episodes, recent searches) | fill `boothRaised`, radius 12 | fill `velvet` | 2 px `bulb` ring |
| Nav rail item | label and icon `cream`, pill `booth` | pill `boothRaised` | 2 px `bulb` ring |
| Hero banner | 2 px `velvetStrong` ring, like a poster | ring in `dust` | 2 px `bulb` ring |
| Bulb pager bulb | `creamSoft` | `bulbBright` | — (not focusable; Tab skips it) |
| Player controls | as icon buttons, over the video | as icon buttons | as icon buttons |

Transitions: 150 ms ease-out for state changes (DESIGN.md §3), none with `disableAnimations`.

## 5. Design

### 5.1 `Pressable` (`lib/app/widgets/pressable.dart`, new)

One widget for every card-like or row-like clickable thing: `onTap`, an optional `onSecondaryTap` (right-click, K5), and a builder that gets the current states (`hovered`, `pressed`, `focused`) and draws the look from §4. Inside it:
- A `FocusableActionDetector`: Enter and Space activate it, the focus ring follows rule 5, and `mouseCursor: SystemMouseCursors.click` is set when it has an `onTap`.
- Press tracking from pointer down and up, with no ink.
- Semantics: a button with a label (as `PosterCard` does today).

Its users: `PosterCard`, `ContinueCard`, the hero banner, episode rows, credits, settings rows, download rows, recent searches, choice-picker rows and the bulbs (no focus for these). Buttons and chips stay Material widgets, styled through the theme's `overlayColor`, `backgroundColor`, `side` and `mouseCursor` for each state.

### 5.2 Theme (`marquee_theme.dart`)

- `splashFactory`: `NoSplash.splashFactory` when `isDesktop`, `InkRipple.splashFactory` otherwise (rule 3).
- `hoverColor`: transparent. Each component draws its own hover from §4, instead of the cream wash.
- Button, chip, icon-button and navigation-rail themes get state colours (`WidgetStateProperty.resolveWith`) from §4.

### 5.3 Rows (`MediaRow` and the other horizontal lists)

- **Arrows** (decision 3): a `MouseRegion` around the row. On hover, round 40 dp ‹ › buttons (icon-button style, `booth` fill, `velvet` border) fade in at the start and end edges, over the gutter, centred on the posters. Each moves the row by its visible width minus one poster, 250 ms ease-out. An arrow hides at its end of the list. Desktop only. A paged row loads its next page when the arrow reaches the end, as a scroll would.
- **Drag:** the row's `ScrollConfiguration` lets the mouse drag too (as the hero carousel does). A drag beyond the tap slop never opens a poster.
- **The wheel** keeps scrolling the page (decision 3).
- Shared by `MediaRow`, the Continue row, credits and the season chips: a `DesktopRowScroller` wrapper in `lib/app/widgets`.

### 5.4 Keyboard and mouse back (`lib/app/shell`)

- `Shortcuts` and `Actions` above the shell (desktop only): Ctrl+F and `/` → the Search tab with its field focused; Ctrl+1–5 → that tab; Esc and Alt+← → Back (the same pop as the back button and Android's Back); F5 and Ctrl+R → a `RetryIntent` that the `ErrorView` on screen handles, if there is one.
- `/` and the letter keys never fire while a text field has focus. Esc in a dialog, a menu or a text field does what they do first. The player keeps its own keys (it's above the shell).
- **The mouse's back button** (`kBackMouseButton`): a `Listener` at the root goes back. The forward button does nothing.

### 5.5 Wide windows

New constants in `MarqueeSpace`: `measure` (about 640 dp, ~70 characters of `body`) and `readingWidth` (900 dp). Details' synopsis is capped at `measure`. The episode list, Settings, Downloads and the Activity log sit in a start-aligned `ConstrainedBox(maxWidth: readingWidth)`. Rows, grids and the hero are untouched (decision 6). DESIGN.md §8 records each screen's cap.

### 5.6 The window (K5)

- `window_manager` (already used for full screen): `setMinimumSize(800 × 560)`, and the size, position and maximised state saved on close or move (debounced) in `shared_preferences`, and restored before the first frame.
- If the saved position is off every connected display, the window opens centred at the default size.
- **Wayland doesn't let apps place their windows:** on Wayland only the size and maximised state come back, and the compositor (Hyprland, KDE) places it. On X11 and Windows the position comes back too.
- The window never opens full screen, even if it was closed in full screen from the player.

### 5.7 Right-click (K5)

`Pressable.onSecondaryTap` opens a small menu (`MenuAnchor`, `booth` panel, radius 16, rows in the §4 list-row style) at the pointer. Posters: Open, Play, Add to favorites / Remove from favorites, Download. Episodes: Play, Download. Every label is in the ARB files, and it works in RTL. Desktop only; a long-press on phones stays as it is.

## 6. Tests

- **The cursor test** (`test/desktop/cursor_test.dart`, new): for each main screen (Home, Search, Details, Library, Downloads, Settings, a genre) it moves a mouse pointer over the centre of every `Semantics(button: true)` node and checks the active cursor is `click` (`RendererBinding.instance.mouseTracker.debugDeviceActiveCursor`). It runs in English and Arabic, at 1280 × 800.
- **The states:** a widget test per component that hovers, presses and focuses it and checks the colours from §4 and that the focus ring only shows in keyboard mode.
- **Rows:** hovering shows the arrows; an arrow moves the row a page and hides at the end; a mouse drag scrolls without opening a poster; RTL swaps the arrows.
- **Shortcuts:** each key goes where §5.4 says, and doesn't fire while typing in Search.
- **No relayout on hover:** hovering a poster in a row of 20 rebuilds only that card (a build counter).
- **Screenshots:** `screenshots_test.dart` adds desktop shots with a poster, a button and a list row hovered, and a row's arrows showing, in English and Arabic.
- **Frame times:** the scroll perf test on this PC (Linux profile) with the mouse moving over posters stays within budget.

## 7. Milestones

### K0: Audit
- [x] Walk every desktop screen with the mouse on this PC (KDE Wayland) and the laptop (Hyprland), in English and Arabic. List every clickable thing: does it show the pointer, and what does hover look like? (2026-12-01: the probe test on every tab, the owner on the laptop; §8.1)
- [x] Find why Material buttons and `InkWell` show no pointer where they don't (our code, Flutter's Linux embedder on Wayland, or the cursor theme), and on Windows. (2026-12-01: Flutter's desktop default, everywhere; §8.1)
- [x] Record the findings in §8 and adjust §4 and §5 if needed. (2026-12-01; §5's changes are listed in §8.1)

### K1: The states, signed off
- [x] Build the §4 states on `PosterCard`, the filled and outlined buttons, an icon button and a settings row (`Pressable` and the theme). (2026-12-01, `7f6f7be`; `test/desktop/states_test.dart`)
- [x] Show the owner the hover and press screenshots (Linux, English and Arabic). Change them until the owner OKs them (decision 9). (2026-12-01: shots 80–89 of `integration_test/screenshots_test.dart` and the sheets `build/screenshots/k1-states-*.png`, then the owner tried the AppImage: "everything looks great but the hover state on a movie genres is a little weird"; the chips were fixed, §8.2)
- [x] Write the final states into DESIGN.md §5 (and rule 3 into §6). (2026-12-01; to change with the owner's OK if needed)

### K2: Rolled out everywhere
- [x] Every card and row on `Pressable`; ripples off on desktop; the theme's state colours on every button, chip and the nav rail; the hero banner and bulbs with a cursor and hover. (2026-12-01, `2d67b70`; §8.2)
- [x] The cursor test and the state tests pass; the phone screenshots haven't changed except where intended. (2026-12-01: `test/desktop/` and the full suite pass; every screenshot compared with the run before: only live data changed, and the rail is pixel for pixel Material's)
- [ ] Tried on Windows by hand; a new AppImage on the laptop for the owner. (2026-12-01: the AppImage `v2.0.0-68-g30a6a0b` is on the laptop and this PC, tried by the owner. **Windows deferred**, §8.3)

### K3: Mouse and wide windows
- [ ] Row arrows and mouse drag (`DesktopRowScroller`) on every horizontal list.
- [ ] The mouse's back button.
- [ ] The reading caps (§5.5) on Details, episodes, Settings, Downloads and the Activity log; DESIGN.md §8 updated.
- [ ] Tests pass; tried on Windows by hand; the owner checks on the laptop.

### K4: Keyboard
- [ ] The §5.4 shortcuts; the focus ring only in keyboard mode; a sensible Tab order on every screen (the rail, then the page, top to bottom).
- [ ] Tests pass; CI on Windows.

### K5: Window and right-click
- [ ] Minimum size, and size, position and maximised state remembered (§5.6), checked on Wayland, X11 and Windows.
- [ ] Right-click menus (§5.7).
- [ ] Hover and press in the player controls match §4.
- [ ] Tried on Windows by hand.

### K6: Proof
- [ ] The hover screenshots and frame times recorded (§6); every box above ticked.
- [ ] The owner's check on this PC, the laptop and Windows. Then this plan is done and PLAN.md says so.

## 8. Findings

### 8.1 The missing pointer is Flutter's default, not Wayland (2026-12-01)

A probe test (the start of §6's cursor test) moved a mouse over every button on Home, Search, Library, Downloads and Settings at 1280 × 800 on Linux. **Not one of them asked for the click cursor**: the rail, posters, "See all", the hero's Play, genre tiles, filter chips, Library's tabs and every settings row all gave `basic` (the arrow). The search field gave `text`, as it should.

The cause is Flutter itself. Since 3.47 (and `material_ui` 1.11.1, which we import), `InkWell`, every Material button, `IconButton`, chips, menus and dropdowns default to `WidgetStateMouseCursor.adaptiveClickable`, which is the hand on the web and **the arrow on every desktop platform** ("native conventions"). So it is the same on KDE, Hyprland and Windows, and the AppImage isn't involved (it takes GTK from the system).

What that means for the fix (K2):
- **Buttons:** `mouseCursor: WidgetStateMouseCursor.clickable` in the filled, outlined, text and icon-button themes (`ButtonStyle.mouseCursor`), and `ListTileThemeData.mouseCursor`.
- **`InkWell`** has no theme hook: `Pressable` sets the cursor itself (§5.1), which K2 does anyway.
- **Chips** have no theme hook either (`ChipThemeData` has no cursor): each chip passes `mouseCursor`, or the app gets one small chip wrapper.
- **The `NavigationRail`** has no hook at all (its private `_IndicatorInkWell` takes no cursor), and an outer `MouseRegion` loses to the inner one. The rail's items become our own (`Pressable`), which also gives §4's rail states. The phone's `NavigationBar` stays Material.
- **The hero and bulbs** are bare `GestureDetector`s (no cursor); they move to `Pressable`. The player's controls are `IconButton`s, so the theme fixes them.

**The hand works on Hyprland** (2026-12-01): a throwaway Flutter window with a `click`, a `text` and a `basic` zone showed the right cursor in each on the laptop. The laptop sets no cursor theme, so GTK falls back to Adwaita, which has `pointer`. Nothing to change in the AppImage. The owner's walk on the laptop matched the probe: the arrow everywhere but the search field. With K2's AppImage the hand shows on both Linux machines; Windows is still to see (§8.3).

**Hover:** not walked one by one. The code already says what it is: Material's flat 8% cream wash (`hoverColor`) over every whole box, posters' captions included (§1). §4 stands as proposed, for K1's screenshots.

### 8.2 K2 (2026-12-01)

- **`Pressable`** is an `InkWell` with its own hover, press and focus states, not a new gesture widget: the ripple, Enter and Space, and tap slop stay Flutter's. Hover and press only show on desktop; the focus ring only in keyboard mode. **`StateLayer`** draws a row's hover and press over it and nothing in the normal state, so the row's own colour stays on the `Material` below, where phones draw the ripple. The hero banner and bulbs pass `ripple: false`: they never had one.
- **A `Pressable` is its own button node.** Before, a row's tap merged into its parent's node, with the section header above it: a screen reader read "GENERAL Language English" and "EPISODES 01 Episode 1 22m" as one button. The cursor test found it, because that node's centre fell between the header and the row. A `Pressable` without `onTap` (a genre chip with no genre to open) isn't a button.
- **The desktop rail** (`DesktopRail`) replaces Material's on Linux and Windows only (Material's takes no cursor and paints its hover through the ink well). It copies Material's sizes (56 × 32 pills, 44 dp tabs in the extended rail, 232 dp wide); the screenshots of the rail are unchanged pixel for pixel. Tablets keep Material's rail.
- **A chip has one border, and hover recolours it** (fixed after the owner's try, 2026-12-01: "the hover state on a movie genres is a little weird"). At first `StateLayer` drew a cream border inside the chip's own `velvet` one; the chip's clip cut it, and the two anti-aliased outlines broke into a dashed line. Now the chip's `Material` is the `Pressable`'s `surface`, built with the states, and its border goes `cream` on hover and 2 px `bulb` for the keyboard (`chipBorder`). Details' genre chips and the filter chips; tested in `states_test.dart`, shots 87 and 89.
- **The hero holds while the mouse is over it,** as it does under a finger, so a banner doesn't slide away while you aim at it (DESIGN.md §5). Not in §4 at first; added with the banner's hover.
- **The cursor test checks tap targets, not only buttons:** Material's rail tabs have a tap action and no button flag, and the first version of the test passed them by.
- **The screenshot test's first case had been failing** since the default quality became 2160p · 4K (it tapped a text that now shows twice). Fixed in `0761b0a`.
- **The player:** its icon buttons get the hand from the theme, and the seek bar shows it too. Hidden controls are under `IgnorePointer`, so the cursor still hides with them. A click on the video itself keeps the arrow: it pauses, it isn't a button.

### 8.3 Windows, deferred (2026-12-01)

The owner has no Windows PC at the moment (maybe from 2026-12-02). Nothing Windows-specific was written: the code checks `isDesktop`, which is Linux and Windows alike, and the desktop tests (`test/desktop/`) run once as Linux and once as Windows (`TargetPlatformVariant`). What they can't show is the real Windows embedder drawing the cursor and the window. When a Windows PC is there, in one go:

1. `fvm flutter pub get`, then `fvm flutter analyze` and `fvm flutter test` (the whole suite, `test/desktop/` included).
2. CI's Windows job: push, then `gh workflow run ci.yml` (it doesn't start on pushes to `main`).
3. By hand, `fvm flutter run -d windows` (or the installer from `tool/build_windows_installer.ps1`), English and Arabic, at 100% and 150% scaling: the hand on the rail, posters, the hero and its bulbs, rows, chips, buttons and the player's controls; the text cursor in Search; hover and press as DESIGN.md §5; no ripple; Tab shows the ring and a click doesn't; the hero holds under the mouse.
4. Tick K2's last box, and from then on decision 8 as written (CI on Windows at the end of each step, K3 and K5 by hand too).

## 9. Risks

- **Wayland cursors.** Settled (§8.1): the app never asked for the hand, and GTK draws it on Hyprland when asked.
- **Drag vs. tap in rows.** Mouse drag could open a poster by accident, or make a click feel late. The tap slop must hold (tested).
- **Hover rebuilds while scrolling.** A pointer resting on a scrolling row hovers each poster in turn. Only colours change and only one card rebuilds (rule 4), and the perf test checks it.
- **Shortcuts vs. typing.** `/` and Ctrl+R must never fire while a text field has focus (tested).
- **Window restore on a missing monitor**, or on Wayland, which ignores positions (§5.6).
