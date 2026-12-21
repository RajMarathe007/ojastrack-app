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
| Fonts | Inter + Outfit bundled in `app/assets/fonts` (SIL OFL); never downloaded at runtime |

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
| Profile / settings | `user_profile`, `settings` (quiet hours, theme) |
| Scheduler | `activities` (title, category, start time, duration, rule_type, days_mask, one_time_date, active), `activity_occurrences` (date, status, rescheduled_to) |
| Diet | `meal_slots`, `meal_entries` (date, slot, text, protein g, carbs, fats, kcal), `saved_meals` |
| Targets | `nutrition_targets` (protein, carbs, fats, kcal, effective date, auto/manual) |
| Workout | `workout_plans` (day mask), `plan_exercises`, `workout_sessions`, `set_logs` |
| Water | `water_settings`, `water_logs` |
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

Five tabs: Today · Plan · Nutrition · Workout · Progress, plus a global quick-add (+) button.

## Signature features (added in Phase 1)

- **Living Sky:** the background follows the real sun at the user's city (offline NOAA solar math, no GPS). Day phases (dawn/day/dusk/night) come from the sun's elevation, not fixed hours.
- **Sky Dial:** today's real sun-elevation curve with a live sun/moon, aligned above a 24-hour ribbon of the schedule and a "now" needle; shows daylight left and golden hour.
- **Theme packs:** Living Sky, Aurora (animated northern lights), AMOLED (true black, no animation, saves battery), Paper (calm light).
- **Adaptive targets:** water target rises automatically on training days (~500 ml per hour of workout).
- **Light nudges:** morning-light reminder after sunrise; golden-hour suggestion before sunset.

## Debug-only preview tools

In debug/profile builds (hidden in release): the clock button on Today, and URL parameters in Chrome:
`?time=18:20`, `?demo=1` (sample profile), `?pack=aurora|amoled|paper|livingSky`, `?open=settings`, `?step=0..4` (onboarding).

## Repository layout

```
/app     Flutter app (lib/features/{today,plan,nutrition,workout,water,progress,settings}, lib/data, lib/core)
/server  Go API (cmd/api, internal/{auth,sync,export}, db/migrations, db/queries)
/docs    plan, design, API contract
```

## Phases

| # | Phase | Outcome |
|---|---|---|
| 0 ✅ | Setup, repo, design system, Today-screen mockup | App opens on the phone with the navigation shell |
| 1 ✅ | Local database, onboarding, profile and settings, bundled fonts, Living Sky, theme packs | Data survives restarts |
| 2 | Scheduler + Today screen | Day-rule activities, complete/missed/reschedule — usable daily from here |
| 3 | Water tracker | Target, quick-add, daily progress |
| 4 | Meals, protein, calculator | Per-meal/daily/weekly/monthly totals, saved meals |
| 5 | Workouts + rest timer | Plans, set logging, sessions |
| 6 | Alert engine | Exact-day alerts, actions, snooze, quiet hours |
| 7 | Progress dashboard + streaks | Charts, heatmap, history |
| 8 | Go backend | Auth, `/sync`, `/export`, account delete, deployed for free |
| 9 | Polish, tests, release APK | Final installable app + home-screen widget |

Out of scope for now: automatic nutrition lookup from typed food text (needs a food database/API), social features, server push.

## Dev environment

- Flutter SDK: `C:\dev\flutter` (SDK path must not contain spaces)
- Android SDK (command-line tools only, no Android Studio): `C:\dev\android-sdk`
- Java 17, Go (latest), VS Code with Flutter, Go and SQLTools extensions
- Testing on a real phone via USB or Wireless debugging
