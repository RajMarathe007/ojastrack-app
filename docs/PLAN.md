# OjasTrack — Development Plan

Requirements: [../daily_activity_workout_hydration_diet_requirements.md](../daily_activity_workout_hydration_diet_requirements.md)

## Decisions

| Area | Decision |
|---|---|
| Platform | Android, installed directly as an APK (no Play Store, $0) |
| Frontend | Flutter (Dart), Material 3 with a custom design system |
| Local storage | SQLite via Drift — the phone holds the real data; works fully offline |
| Alerts | Local exact alarms on the phone (flutter_local_notifications), planned a week ahead and planned again whenever the app opens or your data changes, so no background worker and no server |
| Backend | Go API with Gin + GORM and JWT: accounts, sync, export and account delete. Kept small and idiomatic, with a code tour in [server/README.md](../server/README.md) |
| Server DB / hosting | PostgreSQL on Neon free tier; Go API on Render free tier (sleeps when idle, so the first sync after a quiet spell is slower) |
| Units | kg / ml |
| Calories | Optional height, age and sex in the profile; without them only the protein target is calculated |
| State | Flutter built-ins (`InheritedNotifier` + `ChangeNotifier` + Drift streams) instead of Riverpod: fewer dependencies, enough for one user |
| Fonts | Inter + Outfit bundled in `assets/fonts` (SIL OFL); never downloaded at runtime |

## Architecture

```
Phone (Flutter)
  UI ─ AppState / controllers ─ Drift SQLite (source of truth)
                            ─ local alarm engine (exact alarms, actions, snooze, quiet hours)
                            ─ sync client (at start, on coming back, shortly after a change)
                            ─ Health Connect (read only: steps, sleep, weight)
        │ HTTPS + JWT (push/pull changes since last sync)
Go API ─ PostgreSQL
```

Sync: every table has a UUID id (a change to one of Masters' built-in items uses `builtin:` and the item's name instead, the same on every phone), `updated_at` and `deleted_at` (soft delete). The phone pushes changes since its last sync, pulls changes from the server, newest edit wins. Photos and the settings for this phone only (app lock, sync, backups, Samsung Health) never leave the phone.

## Data model

Schedule rules use a 7-bit day mask (Mon=1, Tue=2, Wed=4, Thu=8, Fri=16, Sat=32, Sun=64):
Daily=127, Weekdays=31, Weekends=96, Only Monday=1, Mon & Thu=9.

| Area | Tables |
|---|---|
| Profile / settings | `profiles`, `app_settings` (quiet hours, theme, city) |
| Scheduler | `activities` (title, category, icon, note, start, duration, repeat days/once, days_mask, once_day, active), `occurrences` (activity, day, status pending/done/missed/moved, new start, moved_to_day). No occurrence row means "as planned"; a past item that is not done counts as missed. |
| Diet | `meal_logs` (day, time, slot, text, protein g, optional carbs, fat, kcal), `saved_meals` (text, usual slot, values). Slots are text: Breakfast, Lunch, Snack, Dinner, Post-workout, or any name you type. |
| Targets | On the profile: auto from weight, goal and activity, with optional manual protein, calories, carbs and fat. Weekly = daily × 7, monthly = daily × 30. |
| Workout | `workout_plans` (name, icon, link to its activity: the plan's days and time live on a scheduler activity, so it shows in Plan and Today), `plan_exercises` (name, kind weight × reps / reps / time, sets, reps, kg, seconds, rest), `workout_sessions` (day, plan, activity, title, start, end, feel), `set_logs` (session, exercise, position, set, reps, kg, seconds, rest, done). A session lays out its sets when it starts; sets not done are dropped when it finishes. |
| Prep | `prep_tracks` (name, icon, colour, order, status active / up next / done, target date), `prep_modules` (track, order, title), `prep_lessons` (module, order, title, kind lesson / project / assessment / milestone, ticks for learned, practised, notes and interview Q&A, done at, revision step, next revision, notes text), `prep_cards` (lesson, question, answer, last result, times missed), `focus_sessions` (day, lesson, mode learn / practise / revise, start, end, planned minutes), `practice_logs` (day, lesson, title or link, difficulty), `prep_scores` (day, track, module, kind, title, score, max, notes). The daily study target lives on the profile. |
| Water | `water_logs` (day, time, ml). The base target lives on the profile (auto 35 ml/kg or custom); each day's target adds the training bonus for that day's planned workouts. |
| Body | `body_logs` (day, time, weight kg, waist, body fat, source typed or Samsung Health, its id there, note), `photos` (kind progress / meal / profile / exercise, the row it belongs to, day, time, pose, size, note) and `photo_blobs` (the image and a thumbnail). Photos go into backups but never sync. |
| Health | `health_days` (day, steps, sleep minutes, sleep start and end, when it was read), from Health Connect |
| Interviews | `job_applications` (company, role, stage, applied day, link, source, location, notes, linked track, order), `interview_rounds` (application, kind, time, length, result, topics, with whom, link, notes) |
| Weekly review | `weekly_reviews` (the week's Monday, how it felt 1–5, what went well, what to change, focus area, intention, done at; a draft until done) |
| Masters | Built-in items live in the code; only your own items and your changes to built-in ones are stored. `foods` (name, other names, group, drink or not, protein, carbs, fat and kcal per 100 g or ml, serving and piece sizes, picture, hidden), `saved_meal_parts` (a saved meal's foods: amount, unit, grams and values; `saved_meals` gains a picture), `custom_exercises` (name, other names, measure, muscle group and muscles, equipment, the exercise it moves like, starting targets, notes, hidden), `activity_types` (name, category, icon, picture, length, alert, note, words, order, hidden), `routines` (name, icon, usual days, order) and `routine_items` (title, category, icon, start, length, note, alert), `water_presets` (the water sizes: name, ml, icon, order, hidden, one tap, words). Logging or creating from a list copies its values, so changing a list never rewrites past days. |
| Alerts | No table of their own: alerts are planned from the schedule, the logs and the settings. `activities.alert_before` (empty = your usual lead time, 0 = at the start, -1 = off); alert settings live in `app_settings`. A reminder from the (+) sheet is a one-off activity. |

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

Six tabs: Today · Plan · Fuel (water, meals & protein) · Train · Prep (study & interview prep) · Progress, plus a global quick-add (+) button. The bar shows icons, with a label only on the selected tab.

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

- **Type it like you say it:** "3 eggs and 2 slices whole wheat toast" fills in about 26 g protein (plus carbs, fat and kcal) from a built-in table of common foods (63 at first, 105 since 1.2), including Indian staples (roti, dal, paneer, rajma, idli, poha, sattu…). It reads amounts such as "150g", "2 slices", "a bowl", "half cup". Meals you have logged before fill in your own numbers instead, and anything you type yourself is never overwritten.
- **Smart slot:** the meal slot is picked for you: Post-workout within two hours of a workout, a meal in your plan around now (by its name), otherwise by time of day; a second "lunch" an hour and a half later becomes a snack.
- **Learned quick log:** the Fuel tab, the (+) sheet and the meal sheet offer the meals you eat most for this slot, plus your starred meals, for one-tap logging with undo.
- **Plan link:** logging a meal ticks off the matching meal in your plan, and the timeline shows the protein logged for it.
- **Protein in the Day Score:** the protein ring joins the score once you log meals. Nudges say how much to aim for at the next meal, and in the evening offer one of your own go-to meals that closes the gap.
- **Calculator:** weight in kg or lb, goal and activity (plus height, age and sex for calories) give protein, calories, carbs and fat, shown per day, week (×7) and month (×30). Any target can be set by hand.
- **Roll-ups:** per meal and per slot, today against targets, the last 7 and 30 days (totals, daily average, target-hit count), a protein streak, and a month calendar that fills by how close each day got.

## Signature features (added in Phase 5)

- **Workouts live in your day:** a workout's days and time are a normal activity, so it shows on Today, Plan and the Week Loom. Saving a workout takes over the days of a plain "Strength training" slot (that slot keeps any other days), and a workout with no days stays as a plan you can start any time.
- **Training splits:** Home bodyweight, Full body, Push · Pull · Legs, Upper / Lower and a six-day PPL, with exercises, sets, reps and rest filled in. The one that fits your activity level is marked "For you", and picking one replaces the starter workout at the same time of day.
- **Progressive overload:** every session lays out its sets from last time. Hit every set at the top weight and the next session adds 2.5 kg (1–2 kg for small lifts); bodyweight moves add a rep and holds add time. Fall short and the weight stays. Each exercise says why ("+2.5 kg: you hit 3 × 8 at 60 kg last time"), and the Train tab counts how many are ready to go up.
- **Fast set logging:** each row shows last time next to today's target; tap to tick, tap the numbers to change them (later sets that matched follow along), swipe a set away, add sets or exercises mid-workout. Records (best estimated 1RM, most reps or longest hold) get a star as you lift them.
- **Rest timer:** ticking a set starts a ring countdown with the next set named, −15 / +15 / Skip, a 3-2-1 vibration and a sound at the end, then a "Go" panel.
- **Summary:** time, sets, kg moved and records, a feel rating, "next time, go up" for each exercise, and a one-tap post-workout meal from your usual ones while it still counts.
- **Train tab:** a hero card that changes through the day (today's workout with targets, live, done, rest day with what's next, or a starter), the week's dots, muscle balance against the 10–20 sets a week that build muscle (with a tip that knows what's coming up), your workouts and recent sessions.
- **Joined up:** finishing a workout ticks it off on Today, the Day Score counts an unplanned workout, the nudges say "Time for Push day" / "Push day in progress", the (+) sheet's workout tile follows what's on, and a meal soon after is filed as Post-workout.
- **Exercise library:** 65 exercises with muscle, kind and sensible defaults, found from how you type them ("db bench", "ohp", "rope pushdown"); any name you type works too, and since 1.2 Masters holds exercises of your own.

Since Phase 7 the end of a rest also rings as an alert while the app is in the background.

## Signature features (added in Phase 6): study & interview prep

Built around your own plan, kept in the git-ignored `private/` folder: the Go roadmap and progress in your learning handoff (the newest, so it leads), the hands-on tasks from the roadmap document, and the interview Q&A in your master notes. You keep learning with your AI tutor; OjasTrack holds the roadmap, the time, the progress and the recall. Everything lives in a new **Prep** tab.

### Your Go roadmap, built in
- A **Go backend** track with Modules 1–10 and the LinkedIn milestone, as in the handoff. Setting it up takes one tap: pick the lesson you're on (Module 2 · Lesson 4, Maps) and everything before it is ticked.
- The `.docx` tasks become projects in the matching modules: student records CLI with JSON (Module 2 practical project), Logger interface with file and console versions plus mocks (3), concurrent downloader (5), Book CRUD API tested with Postman (8), author–book relationship with GORM (9), and the final project (10): OjasTrack's own Go backend, Phase 9.
- Topics the `.docx` has and the handoff doesn't are added where they fit: generics (Module 3), reflection and Effective Go idioms (6), file I/O and table-driven tests (7).
- Each lesson follows your cycle, Understanding → Coding → Practice → Recall → Interview readiness, as four ticks: **Learned · Practised · Notes saved · Interview Q&A**. A lesson is done once it's learned and practised; partial ticks show where you left off ("Lesson 3: practice pending").
- Module assessments and projects are items of their own, with a score or a GitHub link.

### Import any roadmap
- A Markdown checklist (`## Module` headings with `- [x]` / `- [ ]` lines, the same format as the handoff's roadmap) becomes a track, with ticked lines already done. Paste it or open a file. This is how new topics come in: ask your AI tutor for a roadmap in that format and import it.
- Importing again updates titles and adds new lessons without losing progress.
- Files: roadmaps and notes can be Word documents (`.docx`), PDFs, Markdown or plain text, or pasted. All of it is read on the phone, offline. Word heading styles become headings, bulleted and numbered lists become items, and Word and Google Docs checkboxes keep their ticks; bold, italic, code, links and tables carry over. In a PDF, larger type becomes headings, bullets (typed or drawn, as browsers print them), checkboxes and numbers become items, monospaced text becomes code, and page numbers and repeated headers are dropped. What was read shows in the box to check before importing. Locked or scanned PDFs, older `.doc` files and pictures get a note on what to do instead.

### Your notes become revision cards
- Import the master notes file (again whenever it grows; cards are matched by question, so nothing doubles up). A preview shows which lessons each part lands on before anything is saved. Each lesson's notes attach to that lesson and read well on the phone (headings, code, tables, quotes), and every interview question with its answer (`### Q1. …` or `**Q: …**`) becomes a card: about 50 from today's file. Parts the app can't place are listed, not dropped.
- Recall: read the question, answer it in your head, reveal, and mark **Got it / Shaky / Missed**.
- **Notes reader**, so studying and revising need no other app: a track's notes as a book, a page per lesson (swipe or ‹ ›), with contents by module, search across every lesson that jumps to and marks the match, text size, selectable text, and **quiz mode**, which covers every answer until you tap it. It remembers where you left off ("Continue: Slices" on the Prep tab), shows a running focus block, and ends each page with Test yourself, Start focus and the next lesson.

### Smart revision
- A finished lesson comes back after 1, 3, 7, 21, 45 and 90 days. Lessons you had finished before tracking them are spread out, a couple a day, so they don't all land at once. A revision is that lesson's cards (or its notes if it has none) and takes a couple of minutes. Mostly "Got it" moves the lesson to the next step; "Missed" brings it back sooner, and those cards come first next time. Time spent revising counts as study.
- The Prep tab's Revision card shows what's due ("4 lessons · 6 cards · ~4m") or when the next one comes back; Today nudges "4 lessons to revise" with a Revise button, and so does the (+) sheet. Each lesson's notes and Q&A are one tap away from its sheet.

### Focus timer and study time
- 25/5 or 50/10 blocks (or your own) on the current lesson, as Learn, Practise or Revise. It runs live like a workout (ring, pause, +5 min, skip the break, a vibration and sound at the end) and logs the minutes.
- A daily target from your 1–2 hours (90 min to start), weekly hours, a study streak, and a study block in your plan (for example weekdays 9–10:30 PM) that is ticked off once you've studied that long. Its title follows along: "Study · Go: Maps".
- Pace and finish date: from your real pace the app forecasts when the roadmap is done (about 90 lessons and projects are left, roughly seven months at three a week) and, with a target date, says whether you're ahead or behind.

### Working with your AI tutor
- **Copy next-lesson prompt:** a ready message on the clipboard with the lesson to teach, your teaching structure (concept, mental model, syntax and examples, deep dive, common mistakes, hands-on practice, interview prep, NOTES TO SAVE with answers), what's done and what's next. Paste it into the chat to start the lesson.
- **Copy progress:** the Completed / Current / Upcoming list, ready to paste into a conversation or the handoff file.

### Practice, scores and projects
- Practice log: coding exercises and problems per lesson, with difficulty and a link, counted per week.
- Scores: module assessments, quizzes, mock interviews, online assessments and contests (score out of max, notes, weak lessons, which come back for revision tomorrow), with a trend line.
- Projects with status and a GitHub link, listed on the track screen.

### After Go: more topics
- Tracks run in order: active, up next, done. When Go finishes (or whenever you choose) the next one starts and the study block's title follows.
- Ready-made tracks to queue, all editable, or import your own: DSA in Go (patterns and about 100 problems), SQL & PostgreSQL, System design, Docker & Kubernetes, Redis & Kafka, Microservices & gRPC, Behavioral & resume (STAR stories).
- LinkedIn milestone: when a track is done (or any time, from the track menu), a journey summary (hours, sessions, modules, projects with links, scores) to write your post from.

### Joined up
- A Study ring in the Day Score on study days; nudges ("Study time · Next: Maps (practice pending)", "No study yet today", "4 lessons to revise", "Study target reached"); a live focus session on Today; Start focus and Revise (or Log study) on the (+) sheet; a demo with two weeks of study, notes, practice and scores for the Chrome preview.
- Since Phase 7, the end of a focus block or a break rings as an alert in the background, and due revisions get a daily alert.

Built in three steps: tracks, roadmaps and the Prep tab; the focus timer and study in Today; then notes, revision, practice and scores.

## Signature features (added in Phase 8): the Progress tab

Built before the alert engine (Phase 7), so the alerts can lean on the same history.

- **One score, over time:** every past day is scored by the same rules as Today's Day Score (activities, water, protein once you log meals, workouts on training days, study on study days), so the history and the live ring never disagree. Week, Month, 3 months or Year, with the average, the change from the stretch before (arrow, number and words), strong days (80+) and the best day, on a line you can drag to read any day.
- **What stands out:** a few plain sentences found in your numbers and ranked by how much they stand out: the score or an area up or down on the stretch before, your best and weakest weekday, an area that drops at the weekend, a streak that's a record or close to one, study hours, strong days.
- **Consistency heatmap:** a calendar for a week or a month, and a contribution graph for 3 months and a year (it scrolls, latest first). Days are shaded by score on one validated colour ramp; today is ringed; days before you started are only outlined. Tap any day.
- **Targets met and streaks:** for each area, how often the target was met on the days it applied (rest days leave workouts out), its current and best streak, and the change on the stretch before. Tap one to open its tab.
- **Trends:** small multiples for water, protein, study, activities and workouts, each against its target as a dashed line with a key beside the chart, so no label covers a bar. Bars that reach the target are solid, the rest lighter; tap one for its value. Daily bars up to a month, weekly averages beyond.
- **Day sheet and recent days:** the last two weeks as a list, each with its score and which areas were met. Any day opens a sheet with its score, every area against its target, and what was missed.
- **Colours checked, not guessed:** chart colours for the five areas and the score ramp were run through a colour-blindness and contrast validator for both the dark packs and Paper, with their own steps for each.
- History reaches back about 400 days.

## Signature features (added in Phase 7): alerts

Built after the Progress tab.

- **Planned, not polled:** a planner turns your plan, today's logs, running timers and the settings into every alert for the coming week (check-ins for three days), soonest first and at most 150 (Samsung allows 500 alarms an app). The app plans again shortly after anything changes and whenever it comes back to the front, and changes only the alerts that differ from what the phone holds. Alerts survive a restart.
- **Activities:** an alert before each planned activity on its exact days, at your usual lead time (5 min) or its own (at the start, 10, 15, 30 min, an hour, or off, in the activity editor). Done, missed and moved items follow along.
- **Water:** check-ins every 90 minutes (or 1, 2 or 3 hours) through your drinking window, only at the times you'd be a glass behind if you drank nothing more. Logging water moves them, and none sits right next to a planned drink.
- **Protein:** check-ins at 2 PM and 8 PM (or your own times), only when you're behind for that point of the day.
- **Revision:** once a day at 8:30 PM when lessons are due, with how many and about how long.
- **Timers:** the end of a focus block, a break or a rest rings even with the app in the background.
- **Buttons that work without opening the app:** Done, + your usual glass (logs the water and ticks off the drink), and Snooze (5 to 30 minutes). They run in the background, write to the database, plan the alerts again (so a check-in or a snoozed alert made pointless by the tap goes, even with the app closed; running timers stay with the app) and tell the open app to refresh. Tapping an alert opens where it points: Today, the water or meals view, revision, or the focus or workout screen.
- **Quiet hours:** activity alerts arrive without sound, water check-ins wait, and timers you start always ring.
- **Alerts screen** (Settings › Alerts & quiet hours): the next alert with a live countdown and the week's alerts by kind, help when the phone holds alerts back, a switch and options for each kind, quiet hours, snooze length, what's coming up by day, and a test alert. In the Chrome preview nothing rings, but the plan shows.
- **Remind me** on the (+) sheet: a one-off item in your plan that alerts on time.
- **Android:** exact alarms (`USE_EXACT_ALARM`, allowed for an app installed as an APK), a boot receiver and a white status-bar icon. On Samsung phones, set Battery to Unrestricted for OjasTrack so alerts are never held back.

## Signature features (added in 1.1)

Built in one batch after Phases 7 and 8, together with Phase 9 (the sync server) and Phase 10 (polish and the widget).

### Weight and progress photos
- **A trend, not the noise:** each day counts one reading (the latest; one you typed beats Samsung Health), and the trend moves a tenth of the way to each reading, so water and salt don't swing it. The weekly rate is a straight line through the last three weeks, and a calm status line says how that fits your goal (lose, keep or gain).
- **Weight screen** (Settings › Weight, or the Progress card): the trend weight with its 7 and 30 day change, BMI, the last weigh-in, a chart over 1 month, 3 months, a year or all of it (drag to read any day), waist and body fat when you log them, every weigh-in by month, and edit or delete with undo.
- **Weigh-in sheet:** a big number with ±0.1 kg buttons (hold to repeat) or the keyboard, when, waist and body fat, a note and photos. From Quick add, the Weight screen, or a Today nudge on the mornings you usually weigh in ("It's been 4 days").
- **Progress photos:** front, side or back, by day, with a before-and-after compare screen and a divider you drag. The profile weight follows your newest weigh-in.

### Samsung Health (read only)
- **Steps, sleep and weight** from Samsung Health through Health Connect (Samsung Health › Settings › Health Connect shares them). OjasTrack only reads; nothing is written back.
- **Today** shows Steps and Sleep (last night's sleep belongs to today, as a bar from evening to morning), each with its goal and streak; they stay out of the Day Score. Before you connect, a one-time card invites you to.
- **Progress** has 7 and 30 day trends with the goal line, averages, the streak and the best day. Weigh-ins from Samsung Health join the weight trend, and one you type on the same day always wins.
- **Samsung Health screen** (Settings): connect, what is read and why, the steps goal (8,000 to start) and the sleep goal (from your bedtime and wake-up time), read now, and disconnect, which keeps what was read.
- It reads at start, on coming back to the app and at midnight, at most every 15 minutes, and only while the app is on screen, because Health Connect answers nothing else. What it reads syncs and goes into backups like the rest of your data.

### Sunday review
- **From Sunday 5 PM to Monday night** Today offers "Your week in review · 3 min", and a reminder rings on Sundays at 7 PM (your own time, in Settings › Alerts) until the week is reviewed. Tapping it opens that week; a snoozed one goes once the week is done.
- **Five steps:** the week in numbers (the Day Score by day, how many days each area was met, water, protein, study and workouts against the week before, the longest streak still going, one highlight and one thing to watch), how it felt (1 to 5), what went well, what to change, and one focus area with an intention for the week ahead. Suggestion chips help; leaving part way keeps a draft, and a finished review can be read, edited or deleted with undo.
- **The week after:** Today shows the focus and how it's going ("Water: 3 of 5 days so far"), and Progress lists past reviews.

### Voice logging
- **Say it once:** "drank 500 ml water and had 2 eggs", "3 sets of 12 push-ups", "studied channels for 45 minutes", "weight 72.4" or "done with gym". What was understood shows as chips to check, change or drop, and Add all logs them with one Undo.
- **Understands how you talk:** numbers as words, glasses (250 ml) and bottles (1 L) or the water sizes you set, Indian foods and your own, times of day ("at 7:30" is a time, not an amount), and several things in one sentence, while "dal and rice" stays one dish. Questions, wishes and plans ("I should drink water") log nothing.
- **Logged the usual way:** water and meals through Today (planned items tick off), study through Prep on the matching lesson or track, workouts as a finished session in Train (or into the live one, with last time's weight when none is said), and weigh-ins like the weigh-in sheet's.
- **From** the microphone in Today's header or "Say it" in Quick add. It uses the phone's speech recogniser, English (India) when the phone has it, and typing always works; the Chrome preview is typing only. With the microphone refused, Open settings goes straight to the app's page.

### App lock
- **Fingerprint, face or the phone's screen lock**, with an app PIN of 4 to 6 digits as a fallback (Settings › App lock). The PIN is kept only as a salted, slow hash in the phone's secure storage; after 5 wrong tries a wait starts at 30 seconds and doubles up to an hour.
- **When it locks:** at a cold start, and on coming back after the time you choose (immediately, 1, 5 or 15 minutes). Lock now locks at once and waits for a tap, so face unlock can't undo it.
- **Never by itself:** screens the app opens (camera and photo picker, file pickers, the share sheet, Health Connect, the Play Store, alert settings, the widget dialog) don't lock it on the way back.
- **Hide in Recent apps** shows a blank card there and blocks screenshots.

### Pictures
- **Moving exercise figures:** every exercise in the library (65) has a figure drawn in code that performs it, sharp at any size and in the app's colours, with a map of the muscles it works (main and helping, front and back). The live workout, the workout editor and the exercise sheets show it; tap it (or "How to do it") for the guide: the moving figure with pause and slow motion, the muscle map, 3 or 4 cues, 2 common mistakes and your own photos of that exercise. Figures hold still when the phone asks for less motion.
- **Foods, activities, tracks and workouts** get Noto emoji pictures (177, bundled, nothing downloaded): each meal by its main food (Indian dishes included), activities by their title and category on Today and Plan, prep tracks on Prep, and workout plans on Train. Anything unknown keeps its icon.

### Your photos
- Progress, meal, profile and exercise photos, taken or picked, kept at up to 1600 px with a small thumbnail in their own file beside the database (`ojastrack_photos.sqlite`). They go into OjasTrack's backups but never to the sync server, and Android's cloud backup leaves that file out, so the database it does back up stays small. After a restore from Android's cloud backup, everything but the photos comes back (photos whose pictures didn't are dropped); OjasTrack's own backup brings the photos back too. Removed photos give their space back the next time the app starts.

### Interviews
- **Applications** from wishlist to offer, or closed: grouped by stage, with filters, reordering, a pipeline bar, the response rate and applications that have gone quiet for two weeks.
- **Rounds:** kind, day and time, length, who, link, topics, notes and result, on a timeline per application with a next-step line. Adding the first round moves the application to Interviewing, and a result offers the next stage.
- **Reminders** at 8 PM the evening before and an hour before; tapping one opens the application. From the evening before, Today shows the round with a countdown, a last-minute checklist from its topics, Join and "Practise 10 min", and asks how it went afterwards. Prep has an Interviews card.
- **Mock interviews** from a track's cards, weak and due ones first, two minutes each: reveal, then Missed, Shaky or Got it, which updates the cards like a revision. The result is saved as a mock score and the time counts as study.

### Backup, restore and export
- **One file holds everything:** every table and every photo in a zip with a manifest. Back up now, or let the weekly automatic backup run (the newest four are kept). Save a backup to Downloads/OjasTrack, share it, or delete it.
- **Restore** checks the whole file first and then replaces everything in one step, so a broken file changes nothing; it takes a safety backup before it starts. A backup from a newer app is refused with a clear message. With sync on, a restore wins over what the server holds, while what another phone adds after it and what Samsung Health read are kept; sync waits while a restore runs, and Samsung Health is read again back to where the restored days end.
- **Export** as spreadsheets (one CSV per table, with readable headers and local times) or JSON.
- Settings for this phone only (app lock, sync, backups, Samsung Health) are never written into a backup, and a restore keeps the phone's own. Erase all data now says what it deletes, signs out of sync first and can delete the backups too. Afterwards the home-screen widget goes back to "Open OjasTrack" and every alert is cancelled, scheduled or already showing.

### Cloud sync (Phase 9)
- **Your own server, optional:** sign in or create an account on the OjasTrack server you deploy (see [server/README.md](../server/README.md)), and the phone keeps a copy there: every table except photos and the settings for this phone only.
- **When:** at start, on coming back to the app, 45 seconds after a change (later changes push that back, up to three minutes), never more than once a minute. Failed runs try again later, waiting longer each time.
- **Rules:** the newest edit wins, by its change time; deletes travel as soft deletes; two phones that change the same row in the same second end up with the server's copy. Sign-in tokens live in the phone's secure storage, never in the database.
- **Sync screen** (Settings › Cloud sync): check the server's address, sign in or create an account, see the status and what's waiting, sync now, sign out, or delete the copy on the server.
- **The server** ([server/](../server/)): Go with Gin and GORM, Postgres on Neon in production and SQLite locally, deployable for free on Render. JWT access tokens (15 minutes) and refresh tokens that rotate on every use and are revoked if one is reused. Tested against the app in an end-to-end run: two phones and a new one converge after conflicting edits and deletes.

### Home-screen widget and polish (Phase 10)
- **Widget:** the Day Score, what's now and next, water and protein, with + water and Done buttons that work without opening the app. It moves on to the next item, and to the next day after midnight, while the app stays closed.
- **What's new** shows once after an update.
- **Alerts ring and buzz:** new notification channels with sound and vibration, a sound check on the Alerts screen that says what keeps alerts quiet when the phone does, and a test alert in 10 seconds.
- **Smaller APK:** split builds per processor; the arm64 one is about 31 MB.

## Signature features (added in 1.2)

Built in one batch after 1.1.

### Masters
Profile & Settings › Your lists › Masters: the lists the app picks from, in one place. Built-in items can be changed or hidden, and you can add your own.
- **Foods:** 105 built-in foods with protein, carbs, fat and calories per 100 g or ml, a serving and a piece size, a group and a picture, each with a named source (IFCT 2017, USDA FoodData Central or the Indian Nutrient Databank). Change or hide any of them, or add your own with other names ("chapati, phulka"); the meal sheet, voice and pictures use them, and hidden foods still match what you type and say.
- **My meals:** meals you eat often, made of foods with amounts (by piece, serving, g or ml) that add up as you change them, or with their totals only. Log one in a tap from the meal sheet, from half to double. An estimate can be saved as a meal, and words the food list doesn't know can become a food on the spot.
- **Exercises:** the 65 built-in exercises and your own, with muscle group, the muscles on a map, equipment, the exercise it moves like (for its figure), starting targets and notes. Your names come first everywhere: the picker, targets and progression, muscle balance, voice and export. Renaming one of yours asks first, then renames it in your workouts and history too.
- **Workout plans:** reorder, duplicate and delete your workouts, with Undo; Train links here.
- **Activity types:** the types smart entry knows, each with a category, icon, length, alert and note. Your own types and words come first, and a new activity can start from a type.
- **Routines:** a set of activities with their times, added to chosen days or one date. Applying one adds only what's missing, shows clashes and can leave them out, and has Undo. A day of your plan can be saved as a routine.
- **Water sizes:** your glasses and bottles (to start: Small glass 150 ml, Glass 250, Mug 300, Small bottle 500, Sports bottle 750, Bottle 1 L), with words voice understands. The Log water sheet shows them, and one of them is what one-tap water adds: the widget, the alert's button and a spoken "drank water".
- **The rules:** built-in items stay in the app and only your changes are stored, so a later version can still improve the defaults; whatever you log or create copies the values, so changing a list never rewrites past days; deletes have Undo; and everything syncs, backs up and exports with the rest of your data.

### A line to begin
- **An opening card** with a short quote at every start and after 10 minutes or more away, after the app lock: 116 lines, famous ones with their authors, Indian wisdom (the Gita, the Upanishads, the Yoga Sutras, the Thirukkural, Kabir and more) and short lines of OjasTrack's own. It fades after about three seconds (longer for a longer quote), a tap skips it, TalkBack reads it, and no quote comes back until every one has had its turn.

### A new icon
- **Sunrise ring:** a warm sun rising inside a bold O on night blue, with a one-colour version for themed icons. Replaced in 1.3.

## Signature features (added in 1.3)

### A new icon
- **Day wheel:** the whole day as a 24-hour dial, noon at the top and midnight at the bottom, cut into six parts in the app's own colours (meals, workout, plan, sleep, water and study), with a sun at noon and a moon at midnight. An athlete sprints at its centre, pushing off the night towards the warm part of the day, all on night blue. The violet glow behind the runner and the warm light on its front edges are ojas, the glow of vigour.
- **Everywhere the mark shows:** an adaptive icon with a one-colour version for themed icons (the day as one band, the runner as one silhouette), a status-bar icon of the runner leaving an open dial, both start-up screens, the web icons and the favicon. On the lock screen and the welcome pages the day lights up round the dial from midnight, the moon and then the sun come out, and the runner strides in and catches the light; then its glow breathes slowly (it holds still when the phone asks for less motion). The app's mark and the launcher icon draw the same shapes: `lib/core/art/ojas_mark_shapes.dart` and the layers in `android/app/src/main/res/drawable`.

### Voice that understands
- **What the phone heard, put right:** the app waits for the phone's final words (some phones say they're done before sending them), tries the phone's other readings too, and puts right a word it mishears where the sentence makes the meaning clear: "prank two glassess of water" logs 500 ml. Words that only sound like a food or an exercise ("had a nice walk", "talked for 20 minutes") are left alone, and a dish the food list doesn't know keeps its name.
- **What isn't a log:** a goal ("my target is 3 litres of water"), a habit ("drink 3 litres of water daily"), a question ("did I drink water today?", "was a banana okay before gym?"), food given to someone ("gave the kids 2 glasses of milk") and watering the plants ("paudhon ko paani diya") log nothing, though "tulsi water" is drunk; a meal still to come ("having lunch at 2", said at 10) is a plan, and lunch done once it's under way (said at 2:30); an errand ("pick up milk and eggs") is a plan, never food eaten; and "kal" with something done ("kal paani piya") was yesterday, so it isn't logged today. "Had 2 eggs, nothing else" logs just the eggs, and "kam oil wala paratha" the paratha.
- **English (India) first:** it listens in English (India) when the phone has it and quietly falls back to English when it doesn't. Hindi and Marathi words work inside English sentences: "do glass paani piya", "ek kela khaya", "doodh piya".
- **Done, said simply:** "gym done", "finished my walk", "meditation completed", "ate lunch" or "gym ho gaya" ticks off the plan item of that kind; something done that wasn't planned ("meditated for 15 minutes", "had dinner") is added to today as done, with Undo. A question ("is the gym done?") changes nothing.
- **Workouts and sports:** "jogged 3 km", "12 surya namaskars" and "played badminton for an hour" are logged as workouts; a sport said without a time counts as an hour, and watching a match logs nothing.
- **Mealtime first:** "for lunch I had dal and rice" logs one lunch.
- **What the phone heard:** a long press on the words shows every reading the phone offered, the language it listened in, and which reading was used.

### Plan by voice
- **Say it as you would:** "remind me to call mom at 7", "meeting tomorrow at 10 for 30 minutes", "gym every weekday at 6 am", "dentist on Friday at 4, remind me 15 minutes before", "every Monday and Thursday call Asha at 5", "meeting with Kabir tomorrow 3 to 5". It goes into your plan, once or repeating, with an alert on time or before.
- **Days said together:** "every Monday and Thursday" repeats each week; without "every" ("visit Asha this Saturday and Sunday", "Saturday aur Sunday ko walk") it's a plan on each day, once, the later days following the first ("next Monday and Tuesday" are in the same week). A routine said over a range repeats ("gym from Monday to Friday at 6 am" and "Monday se Friday tak gym" are every weekday); anything else said over a range, or a range said with this or next, is on each of its days, once ("workshop from Monday to Wednesday at 10 am", "Monday se Friday tak mock test hai 10 baje"). What lasts the whole range is one plan on its first day: time off, a trip or an event ("leave from Monday to Wednesday", "school is closed from Monday to Wednesday", "Monday te Wednesday shala band aahe", "taking a break from gym from Monday to Wednesday", "Goa trip from Friday to Sunday", "shaadi from Friday to Sunday"), a stay said without a time ("Nani is here Monday to Friday", "Nani aa rahi hai Friday se Sunday tak") and a task for any day of it ("pay the electricity bill any day from Monday to Friday"); a visit at a time is on each day ("Nani's physio is coming at 10 from Monday to Friday"). Moving a plan ("move the dentist from Thursday to Friday", "dentist ko Thursday se Friday pe shift karna hai", "can we shift the class from Monday to Tuesday", "remind me to move the meeting from Monday to Tuesday") makes none, while a chore asked for on each day is a plan ("remind me to move the car Monday to Friday at 8").
- **Times as people mean them:** a bare 7 is the next 7 to come, breakfast at 12 is noon, a meeting or class at 9 is in the morning, bed at 11 is at night, a reminder for an hour coming in the next two and a half hours is that one ("pick up Kabir from tuition at 7", said at 6 PM) unless it is only in the day ("go to the bank at 9", said at 8 PM, is the next morning), said late at night lunch or the dentist at 1 is the next afternoon while "remind me at 12 to soak the rajma" is midnight, an alarm for 6 for school is 6 AM, "from 9 to 5" lasts eight hours, and a time already gone today is tomorrow unless you say today (then the chip says it has passed). "wake me at 8" is in the morning and "wake me at 6" the next 6 to come (said at night, the morning), an hour right after a day needs no "at" ("tomorrow morning 7"), and just after midnight "tomorrow" means the coming day.
- **Hindi and Marathi:** kal or udya (tomorrow), aaj (today), parso, subah or sakali, dopahar, sham ko, raat ko, baje and vajta work inside English sentences: "remind me kal subah 7 baje to call Asha"; "kal subah 6 baje utha do" is a wake-up at 6 tomorrow morning, and so is "mala 6 vajta uthav" said at night.
- **Set a time:** said without a time ("call the plumber tomorrow", or just "call the plumber"), the chip shows the day and Set a time. A tap asks for the time, so does Add all, and a plan without one isn't added: it waits in the sheet.
- **Check it first:** tap a plan to change its name, repeat, day, time, length and alert before Add all.

## Signature features (added in 1.4)

### Frame your picture
- **Crop or rotate:** tap your picture in Profile & Settings and choose Crop or rotate, or frame a new picture as you add it. Drag to move it, pinch, double-tap or use the slider to zoom, turn it a quarter at a time, and Reset to start again. What the circle shows is what's kept, as a sharp square of up to 512 pixels.
- **Frame it again:** the whole photo stays with the picture, so framing it again starts where you left off, and Undo brings the last framing back.

### A sound for each alert
- **OjasTrack tones:** seven short sounds of the app's own, built from pure tones by `tool/make_tones.dart` (nothing sampled): Chime, Water drop, Marimba, Bell, Pulse, Rise and Spark, plus Vibrate only.
- **Each kind its own:** activities ring with Chime, water with Water drop, protein with Marimba, revision with Bell and timers with Pulse until you pick others in Alerts, under Sounds. Tap a sound to hear it as that kind would ring (timers on the alarm volume), or use one for every kind, with Undo. In quiet hours only timers make a sound.
- **On the phone:** each kind and sound has its own Android channel, because Android never changes a channel's sound once it exists. Alerts already waiting, snoozed ones too, move to the new sound, and the channels for sounds no longer used go once none of their alerts is still on the screen. The browser preview plays the tones too.

## Signature features (added in 1.5)

### Say it, from anywhere
- **Opens listening:** the Say it widget, quick-panel tile and app shortcut open OjasTrack with the microphone on, past the opening quote (it comes another time). Behind the app lock, it waits until the app is unlocked.
- **Goes in by itself:** once all of what you said is understood, with a time for any plan, it counts down from 3 and adds it, with Undo. A tap on a chip, typing, or Add all stops the countdown; words not understood or a plan with no time wait for you. Opened inside the app, the voice sheet works as before.
- **What to say:** the Say it widget suggests a line, a different one now and then, each one read the way the voice sheet reads it.

### More widgets, quick-panel tiles and shortcuts
- **Widgets:** Today (the Day Score, now and next, water and protein), Water (today's water and a button for your one-tap size), Say it, and a quick bar (Say it, your one-tap water with today's water as a ring, a meal, focus and a reminder). All four draw from the one state the app saves, and the water ones start again after midnight while the app stays closed. Profile & Settings, Widgets and tiles adds any of them.
- **Tiles:** Water adds your one-tap size in the background and shows "1.2 of 3 L"; Now shows what's on now and ticks it off, or opens Today; Say it opens the app listening. On the lock screen they show only their names, and a tap asks to unlock first. On Android 13 and newer, Widgets and tiles adds a tile with one tap.
- **Shortcuts:** touch and hold the app icon for Say it, Log water, Log meal, Remind me and Focus. They open the app as it is, like a widget tap.

## Debug-only preview tools

In debug/profile builds (hidden in release): the clock button on Today, and URL parameters in Chrome:
`?time=18:20`, `?demo=1` (sample profile, starter routine, ten days of history, three weeks of water and meals, a Push · Pull · Legs split with three weeks of workouts, the Go roadmap at Module 2 with DSA up next, an evening study block, two weeks of study, sample notes with revisions due, practice and scores), `?demo=empty` (profile only), `?pack=aurora|amoled|paper|livingSky`, `?open=settings|new|item|water|meal|targets|alerts|remind`, `?open=workout` (start or resume today's workout; `&done=3` ticks its first three sets), `?open=summary|editor|split`, `?tab=plan|fuel|train|prep|progress`, `?open=library|setup|import|track|lesson` (Prep), `?open=start|focus|log` (focus sheet, a block started now, study time log), `?open=revise|notes|importnotes|practice|score` (`notes` is the reader: `&find=slice` searches, `&quiz=1|0` turns quiz mode on or off), `?tab=progress&range=week|month|quarter|year`, `?open=day` (Progress: yesterday's day sheet), `?view=meals` (Fuel), `?scroll=900` (Fuel, Train, Progress), `?step=0..4` (onboarding), `?open=body|weighin` (weight), `?open=backup|sync|health|whatsnew`, `?open=interviews|mock`, `?open=review|reviews` (this week's review, past reviews), `?open=voice`, `?open=emoji|figures` (every picture and every exercise figure), `?open=masters`, `?open=quote` (the opening quote; it stays until tapped). `?demo=1` also adds sample applications and interview rounds and last week's review. The demo writes a few hundred rows, so give its first load about half a minute.

## Repository layout

One repository, [github.com/RajMarathe007/ojastrack-app](https://github.com/RajMarathe007/ojastrack-app). The Flutter app sits at the root, so a fresh clone runs with `flutter pub get` and `flutter run`.

Branches: `master` holds the code and its history, and all work happens there. `main` holds only a README that points to `master`. To clone the code, run `git clone -b master https://github.com/RajMarathe007/ojastrack-app.git`.

```
lib/       app code: core/, data/, domain/, features/{today,plan,fuel,meals,water,train,figures,prep,interviews,progress,review,body,health,photos,voice,alerts,widget,backup,sync,lock,quotes,profile,masters,shell,dev}
test/      unit and widget tests (import the app as package:ojastrack/...)
android/   Android project (application id com.ojastrack.app)
web/       Chrome preview (includes sqlite3.wasm, drift_worker.js and the alert tones)
tool/      make_tones.dart, which makes the alert tones (android/app/src/main/res/raw and web/tones)
assets/    bundled fonts and emoji pictures, each with its licence
docs/      this plan
private/   personal files, git-ignored (only its README is committed)
server/    Go sync server (Gin + GORM), added in Phase 9: cmd/server, internal/{config,store,auth,syncer,httpapi}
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
| 5 ✅ | Workouts + rest timer | Plans, set logging, sessions |
| 6 ✅ | Study & interview prep | Your Go roadmap with progress, focus timer, revision cards from your notes, scores and projects, more tracks after Go |
| 7 ✅ | Alert engine | Exact-day alerts with Done, + water and Snooze buttons, quiet hours, for activities, water, protein, revision and timers; Remind me (built after Phase 8) |
| 8 ✅ | Progress dashboard + streaks | Day Score history, what stands out, heatmap, targets met and streaks, trends, any day in full (built before Phase 7) |
| 9 ✅ | Go backend and sync | Gin + GORM server with accounts, `/sync`, `/export` and account delete, deployable for free; the app's sync client (built in the 1.1 batch) |
| 10 ✅ | Polish, tests, release APK | Home-screen widget, What's new, alerts that ring and buzz, split APKs (1.1.0) |
| 1.1 ✅ | Signature features | Weight and photos, Samsung Health, Sunday review, voice logging, app lock, pictures and exercise figures, interviews, backup and export |
| 1.2 ✅ | Masters, a new icon, opening quotes | Your own foods (105 built in), meals, exercises, workout plans, activity types, routines and water sizes; the Sunrise ring icon; a quote each time the app opens |
| 1.3 ✅ | Voice that understands, plans by voice, a new icon | Misheard words put right, English (India) first, Hindi and Marathi words; "gym done" said simply; sports and surya namaskar as workouts; plans and reminders by voice, with Hindi and Marathi day words, asking for a time when none is said; the day wheel icon |
| 1.4 ✅ | Picture framing and alert sounds | Crop, zoom and rotate the profile picture, framed again from the whole photo, with Undo; seven OjasTrack tones and a sound for each kind of alert, heard before it's picked |
| 1.5 ✅ | Widgets, tiles and shortcuts | Say it from a widget, tile or shortcut, added by itself after a countdown; Water and quick bar widgets; Water, Now and Say it tiles; app icon shortcuts |

Out of scope for now: a full food database or online nutrition lookup (105 built-in foods and your own in Masters cover it offline), social features, server push.

## Dev environment

- Flutter SDK: `C:\dev\flutter` (SDK path must not contain spaces)
- Android SDK (command-line tools only, no Android Studio): `C:\dev\android-sdk`
- Java 17, Go (latest), VS Code with Flutter, Go and SQLTools extensions
- Testing on a real phone via USB or Wireless debugging
