# OjasTrack

A daily rhythm tracker for Android: your day's plan, water, meals and protein, workouts, study and progress in one calm app that works offline.

## What it does

- **Today:** what's now and next, a Day Score and nudges that follow the time of day, over a sky that follows the real sun. Steps and sleep from Samsung Health (read only, through Health Connect) show here too.
- **Plan:** activities with day rules (daily, weekdays, weekends, chosen days or once). Mark them done or missed, or move them to a free slot, with undo everywhere.
- **Fuel:** water paced through your waking hours, and meals typed the way you'd say them ("2 rotis and a bowl of dal"), with protein, carbs, fat and calories from 105 built-in foods (Indian staples included) and any you add.
- **Train:** workouts and ready-made splits, progressive overload, a rest timer, and a moving figure and muscle map for every exercise.
- **Prep:** study tracks and roadmaps (import Markdown, Word or PDF), a focus timer, a notes reader, revision cards that come back when they're due, practice and scores, and interviews with mock interviews.
- **Progress:** every day scored by the same rules, a heatmap, streaks, trends, what stands out, and a short review of the week on Sunday evening.
- **Body:** a smoothed weight trend (Samsung Health weigh-ins included) and progress photos.
- **Voice:** say "drank 500 ml water and had 2 eggs", "3 sets of 12 push-ups" or "played badminton for an hour" and it's logged; study time, your weight and "gym done" work too, and "remind me to call mom at 7" goes into your plan with an alert.
- **Masters:** the lists the app picks from, yours to shape: foods (change any built-in one or add your own), meals you eat together, exercises and workout plans, activity types, routines and water sizes. Past days never change when a list does.
- **Pictures:** foods, activities, study tracks and workouts get pictures, and your own photos stay on the phone. Frame your profile picture with crop, zoom and rotate, and frame it again any time.
- **A line to begin:** each time you open the app, a short quote greets you for a few seconds: famous lines with their authors, Indian wisdom, and a few of OjasTrack's own. A tap skips it.
- **Alerts** that ring and vibrate, each kind with its own sound (seven OjasTrack tones, or vibrate only), for activities, water, protein, revision, interviews, the weekly review and timers, with Done, + water and Snooze buttons that work without opening the app, and quiet hours.
- **Without opening the app:** four home-screen widgets (Today, Water, Say it and a quick bar), quick-panel tiles (Water adds your usual glass and shows "1.2 of 3 L", Now ticks off what's on, Say it opens the app listening) and shortcuts on the app icon. Opened from any of them, what you say goes in by itself after a short countdown, with Undo.
- **Yours:** everything lives on the phone (SQLite). App lock with fingerprint, face or a PIN. Backups to one file (photos included), restore, and CSV or JSON export. Optional sync to your own free server ([server/](server/)); photos never leave the phone: sync and Android's cloud backup both leave them out.

It costs nothing to run.

## Install on a phone

```sh
flutter build apk --release --split-per-abi
```

Copy `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (about 31 MB) to the phone and open it. Updates install the same way, over the old version, and keep your data.

Keep to split builds: they carry a higher version code than a plain `flutter build apk`, and Android won't install a lower version code over a higher one.

On a Samsung phone, set Settings › Apps › OjasTrack › Battery to Unrestricted so alerts arrive on time.

## Develop

Requirements: Flutter 3.50+, the Android SDK and Java 17.

```sh
flutter pub get
flutter test
flutter run -d chrome          # preview in the browser
flutter build apk --debug      # build/app/outputs/flutter-apk/app-debug.apk
```

In Chrome, debug builds accept preview parameters, for example `?demo=1&time=18:20`. [docs/PLAN.md](docs/PLAN.md) lists all of them.

## Sync server

[server/](server/) holds the optional sync server: Go with Gin and GORM, Postgres in production and SQLite locally, deployable for free on Render with a Neon database. Its README covers running, testing and deploying it.

## Docs

- [Development plan and phases](docs/PLAN.md)
- [Sync server](server/README.md)
- [Requirements](daily_activity_workout_hydration_diet_requirements.md)

## Credits

- Fonts: Inter and Outfit (SIL Open Font License), in [assets/fonts/](assets/fonts/).
- Pictures: Noto Emoji by Google (SIL Open Font License; Apache License 2.0), in [assets/emoji/](assets/emoji/) with both licences.
