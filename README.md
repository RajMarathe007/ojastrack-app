# OjasTrack

A daily rhythm tracker for Android: your day's schedule, water, meals and protein, workouts and streaks in one offline app.

- **Plan:** activities with day rules (daily, weekdays, weekends, chosen days or once). Mark them done or missed, or move them to another time or day.
- **Today:** a time-aware screen showing what's now and next, a Day Score, and smart nudges, over a background that follows the real sun.
- **Fuel:** a water tracker with a target from your weight and training, pace through the day, learned quick-add amounts, and week and month views.
- Meals and protein, workouts, alerts and progress are coming next (see the plan).

Everything stays on the phone (SQLite). The app costs nothing to run.

## Run it

Requirements: Flutter 3.50+ and the Android SDK.

```sh
flutter pub get
flutter test
flutter run -d chrome          # preview in the browser
flutter build apk --debug      # build/app/outputs/flutter-apk/app-debug.apk
```

In Chrome, debug builds accept preview parameters, for example `?demo=1&time=18:20`. [docs/PLAN.md](docs/PLAN.md) lists all of them.

## Docs

- [Development plan and phases](docs/PLAN.md)
- [Requirements](daily_activity_workout_hydration_diet_requirements.md)
