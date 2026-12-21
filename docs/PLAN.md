# OjasTrack — Development Plan

Requirements: [../daily_activity_workout_hydration_diet_requirements.md](../daily_activity_workout_hydration_diet_requirements.md)

## Decisions

| Area | Decision |
|---|---|
| Platform | Android, installed directly as an APK (no Play Store, $0) |
| Frontend | Flutter (Dart), Material 3 with a custom design system |
| Local storage | SQLite via Drift — the phone holds the real data; works fully offline |
| Alerts | Local exact alarms on the phone (flutter_local_notifications + workmanager); no server needed |
| Backend | Go API (`net/http`, sqlc + pgx, goose migrations, JWT) — backup, sync, export, account delete |
| Server DB / hosting | PostgreSQL on Neon free tier; Go API on Render free tier (sleeps when idle — fine for background sync) |
| Units | kg / ml |
| Calories | Optional height, age and sex in the profile; without them only the protein target is calculated |
| State | Flutter built-ins (`InheritedNotifier` + `ChangeNotifier` + Drift streams) instead of Riverpod: fewer dependencies, enough for one user |
| Fonts | Inter + Outfit bundled in `assets/fonts` (SIL OFL); never downloaded at runtime |

## Architecture

```
Phone (Flutter)
  UI ─ AppState / controllers ─ Drift SQLite (source of truth)
                            ─ local alarm engine (exact alarms, actions, snooze, quiet hours)
                            ─ background sync worker
        │ HTTPS + JWT (push/pull changes since last sync)
Go API ─ PostgreSQL
```

Sync: every table has a UUID id, `updated_at` and `deleted_at` (soft delete). The phone pushes changes since its last sync, pulls changes from the server, newest edit wins.

## Data model

Schedule rules use a 7-bit day mask (Mon=1, Tue=2, Wed=4, Thu=8, Fri=16, Sat=32, Sun=64):
Daily=127, Weekdays=31, Weekends=96, Only Monday=1, Mon & Thu=9.

| Area | Tables |
|---|---|
| Profile / settings | `profiles`, `app_settings` (quiet hours, theme, city) |
| Scheduler | `activities` (title, category, icon, note, start, duration, repeat days/once, days_mask, once_day, active), `occurrences` (activity, day, status pending/done/missed/moved, new start, moved_to_day). No occurrence row means "as planned"; a past item that is not done counts as missed. |
| Diet | `meal_logs` (day, time, slot, text, protein g, optional carbs, fat, kcal), `saved_meals` (text, usual slot, values). Slots are text: Breakfast, Lunch, Snack, Dinner, Post-workout, or any name you type. |
| Targets | On the profile: auto from weight, goal and activity, with optional manual protein, calories, carbs and fat. Weekly = daily × 7, monthly = daily × 30. |
| Workout | `workout_plans` (day mask), `plan_exercises`, `workout_sessions`, `set_logs` |
| Water | `water_logs` (day, time, ml). The base target lives on the profile (auto 35 ml/kg or custom); each day's target adds the training bonus for that day's planned workouts. |
| Alerts | `reminders` |

Totals, averages, target-hit counts and streaks are calculated from the logs with SQL, not stored.

## Calculators

- Protein g/day = weight (kg) × factor by goal: maintenance 1.2–1.6, fat loss 1.8–2.2, muscle gain 1.6–2.2 (higher end for higher activity).
- Calories = Mifflin-St Jeor BMR × activity multiplier, then −15–20% (fat loss) or +10% (muscle gain).
- Carbs and fats split from the calories left after protein. All targets can be overridden.
- Weekly = daily × 7, monthly = daily × 30.

## UI vision — a "living" app

- **Time-aware:** Today screen reorders by time of day; background gradient shifts dawn → night; auto dark mode at night; "Now / Next" card with live countdown.
- **Auto-fill:** meal slot picked from the time; usual meals suggested; today's workout auto-loaded by weekday; water quick-add learns your amounts; smart reschedule for missed items.
- **Smart nudges (on-device):** protein gap before dinner, water pace, streak milestones.
- **Visuals:** animated liquid water bottle, rings merging into a Day Score orb, monthly consistency heatmap, haptics, swipe-to-complete, confetti on milestones.
- **Android:** Material You colors from the wallpaper (or a chosen accent); home-screen widget with rings, "+250 ml" and "check off next task".

Five tabs: Today · Plan · Fuel (water, meals & protein) · Train · Progress, plus a global quick-add (+) button.

## Signature features (added in Phase 1)

- **Living Sky:** the background follows the real sun at the user's city (offline NOAA solar math, no GPS). Day phases (dawn/day/dusk/night) come from the sun's elevation, not fixed hours.
- **Sky Dial:** today's real sun-elevation curve with a live sun/moon, aligned above a 24-hour ribbon of the schedule and a "now" needle; shows daylight left and golden hour.
- **Theme packs:** Living Sky, Aurora (animated northern lights), AMOLED (true black, no animation, saves battery), Paper (calm light).
- **Adaptive targets:** water target rises automatically on training days (~500 ml per hour of workout).
- **Light nudges:** morning-light reminder after sunrise; golden-hour suggestion before sunset.

## Signature features (added in Phase 2)

- **Week Loom:** the next seven days side by side as vertical strips of time, with every activity as a colored thread; today shows a "now" line and done/missed shading. Tap a day to open its plan.
- **Smart entry:** typing a title ("Morning walk", "Deep work", "Protein shake") sets the category, icon and duration automatically; anything picked by hand is never overwritten.
- **Clash check:** the editor warns when an activity overlaps another on a shared day (including one-time items) and offers the nearest clash-free time in one tap.
- **Starter routine:** an empty schedule offers a routine built from the profile's wake-up time, bedtime and activity level (workout days scale with activity).
- **Missed → moved:** past items that were not done turn into "missed" automatically; one tap moves them to the next free slot today (ending at bedtime), another time, tomorrow or any day. Moving to another day creates a one-time copy there.
- **Undo everywhere:** done, missed, moves, water and deletes can be undone from the snackbar.
- **Real streak:** consecutive days with at least 80% of the plan done; days with nothing planned don't break it, and history ignores activities created later.
- **Fair Day Score:** rest days leave the workout ring out; protein joins once meal logging exists (Phase 4).

## Signature features (added in Phase 3)

- **Drink window & pace:** the day's water is paced from your wake-up time to two hours before bed (bedtimes after midnight work). The Fuel tab and Today nudges say whether you're on pace, ahead or behind, and when the next sip is due ("Next 250 ml around 1:58 PM").
- **Hydration curve:** today's (or any day's) intake as a rising line against the even-pace line, with the target and the wind-down zone before bed.
- **Learned quick add:** the quick-add buttons on Fuel, Today and the (+) sheet are the amounts you log most in the last 30 days; your usual amount is marked and drives one-tap nudges.
- **Back-fill and edit:** log any amount at any time on any of the last 120 days; edit or delete entries with undo.
- **Week and month:** last-7-days bars with each day's own target, a month calendar that fills with water, averages, goal-hit counts, best day and a hydration streak.
- **Plan link:** logging water ticks off a hydration item in your plan that is due around now.

## Signature features (added in Phase 4)

- **Type it like you say it:** "3 eggs and 2 slices whole wheat toast" fills in about 26 g protein (plus carbs, fat and kcal) from a built-in table of about 70 common foods, including Indian staples (roti, dal, paneer, rajma, idli, poha, sattu…). It reads amounts such as "150g", "2 slices", "a bowl", "half cup". Meals you have logged before fill in your own numbers instead, and anything you type yourself is never overwritten.
- **Smart slot:** the meal slot is picked for you: Post-workout within two hours of a workout, a meal in your plan around now (by its name), otherwise by time of day; a second "lunch" an hour and a half later becomes a snack.
- **Learned quick log:** the Fuel tab, the (+) sheet and the meal sheet offer the meals you eat most for this slot, plus your starred meals, for one-tap logging with undo.
- **Plan link:** logging a meal ticks off the matching meal in your plan, and the timeline shows the protein logged for it.
- **Protein in the Day Score:** the protein ring joins the score once you log meals. Nudges say how much to aim for at the next meal, and in the evening offer one of your own go-to meals that closes the gap.
- **Calculator:** weight in kg or lb, goal and activity (plus height, age and sex for calories) give protein, calories, carbs and fat, shown per day, week (×7) and month (×30). Any target can be set by hand.
- **Roll-ups:** per meal and per slot, today against targets, the last 7 and 30 days (totals, daily average, target-hit count), a protein streak, and a month calendar that fills by how close each day got.

## Debug-only preview tools

In debug/profile builds (hidden in release): the clock button on Today, and URL parameters in Chrome:
`?time=18:20`, `?demo=1` (sample profile, starter routine, ten days of history, three weeks of water and meals), `?demo=empty` (profile only), `?pack=aurora|amoled|paper|livingSky`, `?open=settings|new|item|water|meal|targets`, `?tab=plan|fuel`, `?view=meals` (Fuel), `?scroll=900` (Fuel), `?step=0..4` (onboarding).

## Repository layout

One repository, [github.com/RajMarathe007/ojastrack-app](https://github.com/RajMarathe007/ojastrack-app). The Flutter app sits at the root, so a fresh clone runs with `flutter pub get` and `flutter run`.

Branches: `master` holds the code and its history, and all work happens there. `main` holds only a README that points to `master`. To clone the code, run `git clone -b master https://github.com/RajMarathe007/ojastrack-app.git`.

```
lib/       app code: core/, data/, domain/, features/{today,plan,fuel,water,profile,shell,common,dev}
test/      unit and widget tests (import the app as package:ojastrack/...)
android/   Android project (application id com.ojastrack.app)
web/       Chrome preview (includes sqlite3.wasm and drift_worker.js)
assets/    bundled fonts
docs/      plan, design, API contract
server/    Go API, added in Phase 8 (cmd/api, internal/{auth,sync,export}, db/migrations, db/queries)
daily_activity_workout_hydration_diet_requirements.md   the requirements
```

## Phases

| # | Phase | Outcome |
|---|---|---|
| 0 ✅ | Setup, repo, design system, Today-screen mockup | App opens on the phone with the navigation shell |
| 1 ✅ | Local database, onboarding, profile and settings, bundled fonts, Living Sky, theme packs | Data survives restarts |
| 2 ✅ | Scheduler + Today screen | Day-rule activities, complete/missed/reschedule — usable daily from here |
| 3 ✅ | Water tracker | Target, quick-add, daily progress |
| 4 ✅ | Meals, protein, calculator | Per-meal/daily/weekly/monthly totals, saved meals |
| 5 | Workouts + rest timer | Plans, set logging, sessions |
| 6 | Alert engine | Exact-day alerts, actions, snooze, quiet hours |
| 7 | Progress dashboard + streaks | Charts, heatmap, history |
| 8 | Go backend | Auth, `/sync`, `/export`, account delete, deployed for free |
| 9 | Polish, tests, release APK | Final installable app + home-screen widget |

Out of scope for now: a full food database or online nutrition lookup (the built-in table covers common foods offline), social features, server push.

## Dev environment

- Flutter SDK: `C:\dev\flutter` (SDK path must not contain spaces)
- Android SDK (command-line tools only, no Android Studio): `C:\dev\android-sdk`
- Java 17, Go (latest), VS Code with Flutter, Go and SQLTools extensions
- Testing on a real phone via USB or Wireless debugging
