# Watched marks and new episodes: plan

Written 2026-12-08. **Status: W1–N2 built 2026-12-08, to check on the phone and the TV. N3 (notifications) is later.**

Two features, in this order, because the second needs accurate watched state:

1. **Mark as watched / unwatched:** a movie, an episode, a season, or everything up to an episode.
2. **New episodes:** show when a followed series gets an episode.

## 1. What the code and the API did before

- `continueFrom` and `playTarget` follow the row with the **newest `updatedAt`** of a series. A careless mark would move Play to the wrong episode.
- Dates are stored in whole seconds, so rows written together tie.
- The player replaces a finished row as soon as the episode plays again: opening a watched episode for a few seconds un-watches it.
- When a caught-up series gets an episode, Continue watching already shows it as "Up next", but unmarked and in its old place, far down the row. Favorites that were never started show nothing.
- Home already loads the episode list of every series in Continue watching whose newest episode is finished.
- A finished episode differs from an unwatched one only by its number's colour.
- **There is no cheap way to ask what changed** (live API, 2026-12-08). `getVideosByIds` returns no `updateDateTime`. `latestSeries` has it, but isn't sorted by it and includes series whose newest episode is months old. So a check is one `videoSeason` request per series: 12–174 KB for eight current series, 461 KB for Friends (234 episodes), 0.1–0.2 s each.

## 2. Decisions (owner, 2026-12-08)

1. **Followed series:** favorites only.
2. **New episodes get their own Home row**, under Continue watching. A series in it leaves Home's Continue watching until it is opened, so it never shows twice. The Library's Continue watching keeps it.
3. **Watched marks are visible buttons**, not a long press.
4. **Notifications:** later (N3).

## 3. Mark as watched

### Rules
1. **Watched** saves a row with `finished: true` and position = duration (0 / 0 when the duration is unknown; the stored flag wins).
2. **Unwatched deletes the row.** An unfinished row at 0:00 would still be the newest and take over Play.
3. **A mark never moves you back.** Compare the furthest marked episode with the series' newest row, in episode order:
   - at or past it (or no history): the furthest marked episode becomes the newest row, so Play offers the one after it;
   - before it: the marked rows are dated just before the newest row, and Play stays where it was.
4. **Bulk marks** are one transaction, dated one second apart in episode order. Episodes already finished keep their rows, except the furthest one when rule 3 makes it the newest.
5. **A mark doesn't bring back** a title removed from Continue watching: move its `hiddenAt` forward in the same transaction.
6. **A short look doesn't un-watch:** the player leaves a finished row alone until 30 s (`resumeAfter`) into the new viewing.
7. Every episode mark offers **Undo**, which restores the exact old rows: a snackbar, or a panel on TV. A movie's button switches back (with the snackbar off TV; on TV, Undo is offered when it was partly watched).

8. **A mark doesn't move the episode list:** it follows the episode watched last, so lists on screen keep their season and block when something is marked (`episodeMarksProvider`).

### Where it shows
| | Episode | Season, or up to an episode | Movie |
|---|---|---|---|
| Phone, tablet | The check on its row | "Watched…" beside Download season | A pill on Details |
| Desktop | The same, and right-click (with "Mark watched up to here") | The same | The same, and a poster's right-click |
| TV | "Watched…", One episode… | "Watched…" beside Download season (alone on Apple TV) | A button on Details |

"Up to" includes earlier seasons. Its list is the block of 50 on screen.

### Code
- `LibraryRepository`: `markWatched(...)`, `markUnwatched(...)` and a restore for Undo, in the Drift and Memory versions. **No schema change.**
- The dating rule is a pure function beside `continueFrom`.
- The actions are in `lib/features/library/watched_flow.dart`, without layout; the buttons in `widgets/watched_button.dart` and `lib/tv/widgets/tv_watched.dart`.

## 4. New episodes

### Rules
1. **An episode is its (season, episode) pair, not its ID**, so a re-upload isn't news. New = pairs in the fetched list that aren't in the stored known set.
2. **The first check of a series only fills the known set.** No alerts on day one.
3. **The known set only grows.** An empty or short answer never causes false alerts later.
4. **Clearing:** opening the series' Details or playing any of its episodes makes everything known. Adding a favorite on Details records its episodes at once.
5. **When:** 5 s after Home opens, and when the app returns to the foreground. Each series at most every 6 hours.
6. **How much:** at most 30 series a run, longest unchecked first, 2 requests at a time. Never while a video is playing.
7. **Always a fresh request:** `episodesProvider` can hold yesterday's list while Home is alive. It is invalidated when something new is found.
8. **Without a connection a run stops** at the first failure. **Failures are silent:** keep what is stored and try on the next run. Log one summary line, without titles.

### Storage
Schema 5, a `series_checks` table: `seriesId` (key), `known` and `fresh` (JSON `[[season, episode], …]`), `checkedAt`, `foundAt`. Removing a favorite deletes its row.

### Where it shows
- **Home row "New episodes"** (phone, desktop, TV), newest find first, with "S2 E5" or "3 new episodes" in `bulb` under the poster. A card opens Details. No row when there is nothing new.
- The same note under the poster in **Favorites**.

## 5. Milestones

- [x] **W1 Watched data:** repository methods, the dating rule, the 30 s rule. *Done when* contract tests pass on both repositories, and `playTarget` and `continueFrom` are tested for: a mark behind, at and past the current episode; up to here; a season; unwatching the newest; a hidden title; a 1,100-episode series.
- [x] **W2 Watched on phone and desktop:** the checks, button, menus, Undo, English and Arabic. *Done when* widget tests pass in both directions, and the cursor test passes.
- [x] **W3 Watched on TV.** *Done when* every action is reachable and `expectNoTraps` passes.
- [x] **N1 New episode checks:** the table, migration and checker, no UI. *Done when* the 4 → 5 migration test passes, and `fake_async` tests cover first check, new episode, short answer, failure and the 6-hour limit.
- [x] **N2 New episodes UI:** the Home row, badges and clearing, on phone, desktop and TV. Widget tests pass; **still to check:** a real airing series shows its next episode on the owner's phone.
- [ ] **N3 Notifications (later, if wanted):** Android and iOS only, with a Settings switch that asks for permission. Needs a background-work and a notification package. iOS decides when the check runs, so they can be hours late.

Every milestone: `fvm flutter analyze` clean, all tests passing.
