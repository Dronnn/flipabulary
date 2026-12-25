# Flipabulary

Flipabulary is an offline vocabulary and flashcard app for iPhone, iPad, and iPhone Duo. It stores words, translations, examples, stacks, and tags locally, then schedules short self-assessed review sessions with Again and Good. A branded launch screen follows the system light/dark appearance.

## Features

- **Words**: saved/due totals, New/Learning/Learned/Difficult filters, Unicode-aware local search, stack scoping, repeat progress, native swipe-to-delete, and a duplicate warning that names the stack where the same word already exists.
- **Word statistics**: every word shows Good (right) and Again (left) counts, accuracy, total and average time, front/back time split, last and next review, recent answers, the ladder of repeats (tap a bar to move the word), Difficult membership that can be removed or restored, and a one-tap fully-learned/mastery action.
- **Statistics**: a dedicated screen with app time, review time, daily time and answer charts, accuracy, Good/Again totals, learned/mastered counts, and a per-stack breakdown with stack-specific charts.
- **Cards**: required word/translation validation, optional examples, phonetic/part-of-speech details, tags, duplicate warnings, Add another, edit, delete, and single-card review.
- **Stacks**: create, rename, select, delete with a card move/delete choice, per-stack session limits, shuffle, card direction (front first, translation first, or mixed), custom learning steps and rules.
- **Review**: deterministic queue admission, reveal-before-rating for the rating buttons, translation-first privacy, bounded retries, elapsed time, queue sidebar, end-session summary, and resume after relaunch. The card flips in 3D repeatedly between front and back. Swipe left for Again or right for Good from either face for a Tinder-style throw animation; the rating buttons remain available after reveal. Active foreground time and time on each card face are recorded for statistics.
- **Cram**: a paid extra round of practice with the learner's own words in ten modes: quiz, reverse quiz, pairs, true or false, letters, missing letters, scrambled letters, typing, fill the gap, and build the sentence. Every chosen word comes in every chosen mode, and a missed word comes back until it is right. Cram does not change the schedule of the cards. Three days of use are free.
- **Own voice**: the learner can record a word and hear it in the editor and on the card. Recordings stay on the device.
- **Learning model**: every configured short interval must be completed (default 1m, 5m, 10m, 30m, 1h, 3h, 12h, 1d), followed by sequential reviews after 1 day, 3 days, 7 days, 14 days, and one calendar month. Each due long review decreases the counter once; Good advances, and Again always restarts learning. Only the final monthly Good completes automatic training. Overdue reviews stay due; early manual practice cannot skip an interval. Day/month reviews handle calendar and DST boundaries.
- **Widgets**: Summary and List kinds in Small, Medium, Large, and Extra Large, with App Group snapshots, per-widget App Intents, deep links, gallery placeholders, and light/dark rendering. A List widget can use a stack or a named word set; multiple widgets can show different sets with manual order.
- **Import and export**: import CSV/TSV/TXT and legacy Anki `.apkg` decks, with per-deck stacks, duplicate skipping, tag reuse, HTML/cloze cleanup, and a full import preview that lists every word pair. Export CSV, Anki text, or plain Quizlet/Memrise text. Modern zstd-compressed Anki files require re-exporting with older-version support.
- **Large libraries**: list data is cached off the main thread, search keys are precomputed, filtering is bounded and paged, and rows load lazily with native list reuse.
- **Reminders**: opt-in local notifications, permission handling, multiple reminder times per day, weekday/scope/sound settings, a seven-day workload-aware schedule, test reminder, and typed notification routing.
- **Purchases**: StoreKit 2. Cram is unlocked by a subscription (1, 3, 6, or 12 months) or by one purchase forever; everything else is free. Six repeatable one-time tips support the app and unlock nothing.
- **Languages**: live in-app switching between English, German, Spanish, Portuguese (Brasil), French, Russian, Polish, Ukrainian, Simplified Chinese, Korean, Japanese, Vietnamese, Italian, Dutch, Turkish, Indonesian, and the system language.

## Requirements

- Xcode 27.2 or later
- iOS / iPadOS 18.0+
- No third-party dependencies

## Build and test

```sh
xcodebuild -project flipabulary.xcodeproj -scheme flipabulary \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build

xcodebuild test -project flipabulary.xcodeproj -scheme flipabulary \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

The WidgetKit extension is embedded as `FlipabularyWidgetsExtension`. The app and extension share widget data through the `group.com.mrmaier.flipabulary` App Group.

## Local StoreKit

`flipabulary/Resources/Flipabulary.storekit` contains the local catalog of the Cram subscriptions, the purchase forever, and the tips, used by the shared scheme. Product prices and availability are read from StoreKit at runtime; when no catalog is available the Support and Cram purchase screens show an unavailable state instead of a dead purchase button.

## Typography

Poppins is not bundled in this repository. The typography layer uses Poppins when the licensed font is available and otherwise falls back to the Dynamic Type-scaled system rounded face.

## Repository scope

The public repository contains application source, tests, widget extension, assets, README, local StoreKit configuration, and the Xcode Cloud manifest.
