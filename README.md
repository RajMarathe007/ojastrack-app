# OjasTrack

A daily rhythm tracker for Android: your day's schedule, water, meals and protein, workouts and streaks in one offline app.

- **Plan:** activities with day rules (daily, weekdays, weekends, chosen days or once). Mark them done or missed, or move them to another time or day.
- **Today:** a time-aware screen showing what's now and next, a Day Score, and smart nudges, over a background that follows the real sun.
- **Fuel:** a water tracker with a target from your weight and training, pace through the day, learned quick-add amounts, and week and month views.
- Meals and protein, workouts, alerts and progress are coming next.

Everything stays on the phone (SQLite). The app costs nothing to run.

## Branches

| Branch | Contents |
|---|---|
| `main` | This README only |
| [`master`](https://github.com/RajMarathe007/ojastrack-app/tree/master) | The app's code, docs and full history |

## Get the code

```sh
git clone -b master https://github.com/RajMarathe007/ojastrack-app.git
cd ojastrack-app
flutter pub get
flutter run -d chrome          # preview in the browser
flutter build apk --debug      # Android APK
```

If you already cloned `main`, run `git switch master`.

## Docs

- [Development plan and phases](https://github.com/RajMarathe007/ojastrack-app/blob/master/docs/PLAN.md)
- [Requirements](https://github.com/RajMarathe007/ojastrack-app/blob/master/daily_activity_workout_hydration_diet_requirements.md)
