# Product Requirements: Daily Activity, Workout, Hydration & Diet Mobile Application

## 1. Product Goal
Create a single mobile application for daily activity scheduling, workout execution, water intake tracking, and meal-level protein and nutrition logging. Users can schedule activities on exact days (daily, single days like Monday only, weekends, or custom day sets), type what they ate with protein amounts per meal, calculate daily/weekly/monthly nutrition targets, and stay on track through a reliable alert and tracking system.

## 2. Core Functional Requirements

### A. Day-Specific Activity & Routine Scheduler
- **Schedule Rules on Creation:** When creating an activity, the user selects a start time, duration, category, and schedule rule:
  - **Daily:** Repeats every day.
  - **Specific Weekday(s):** Select individual days (for example, *Only Monday*, or custom combinations such as *Monday & Thursday*).
  - **Preset Groups:** Quick selection for *Weekdays (Mon–Fri)* or *Weekends (Sat–Sun)* with optional custom day edits.
  - **One-Time:** Scheduled for a single date.
- **Daily Execution & Rescheduling:** Users view today's scheduled items in order, mark items completed or missed, and reschedule missed items to another slot today or to a future day.

### B. Free-Text Meal & Protein Entry + Automatic Calculation
- **Typed Meal Logging by Diet/Meal Slot:** Users select or name the diet/meal slot (such as *Breakfast*, *Lunch*, *Snack*, *Dinner*, *Post-Workout*, or a custom meal name), type what they ate in free text (for example, *"3 eggs and 2 slices whole wheat toast"* or *"150g grilled chicken and rice"*), and enter the **protein intake (in grams)** taken in that meal (along with optional carbs, fats, or calories).
- **Automatic Roll-Up Calculations:** The app automatically sums:
  - **Per-Meal Protein:** Total protein logged under each diet/meal entry.
  - **Daily Total Protein:** Sum of protein across all meals/diets logged today, compared against the daily protein target (showing grams consumed and grams remaining).
  - **Weekly & Monthly Totals and Averages:** Automatic roll-ups of protein intake (and optional carbs/fats/calories) across the current **week** and **month**, including daily average intake and target hit count.
- **Saved Meals / Quick Reuse:** Previously typed meal descriptions and protein values can be saved or reused for faster logging.

### C. Daily, Weekly & Monthly Protein & Macro Calculator
- **Target Calculation Inputs:** Users enter body weight (kg or lbs), activity/workout level, and goal (maintenance, fat loss, muscle gain) to compute recommended daily protein (g) and optional daily carbs (g), fats (g), and calories (kcal).
- **Multi-Timeframe Projection:** Displays calculated targets and actual intake across **Daily**, **Weekly** (7-day), and **Monthly** (30-day) views, allowing users to adjust targets manually at any time.

### D. Workout & Water Intake Tracking
- **Workout Tracker:** Users schedule workouts on specific days, log exercises/sets/reps/duration, use a rest timer, and mark workouts complete.
- **Water Intake Tracker:** Users set a daily water target (mL or oz), log intake via quick-add buttons or custom amounts, and track daily/weekly/monthly hydration progress.

### E. Unified Tracker & Alert System
- **Progress Tracker:** Tracks completion across **Scheduled Activities**, **Workouts**, **Water Intake**, and **Protein/Diet** on a daily, weekly, and monthly basis, including streak counts.
- **Alert & Reminder Engine:** Sends scheduled local/push alerts tied to exact activity days (for example, alerting on *Only Monday* at the set time), hydration intervals, and protein check-ins. Alerts support snooze, mark-done/log actions, and quiet hours.

## 3. Non-Functional & Quality Requirements
- **Speed & Offline Support:** Logging a meal/protein entry, logging water, or checking off a task works offline and completes quickly without network lag.
- **Clarity & Accessibility:** Clear visual progress bars, readable typography, light/dark mode support, and simple one-screen entry flows.
- **Data Safety:** Secure local storage with optional cloud backup/sync and account data export or deletion.