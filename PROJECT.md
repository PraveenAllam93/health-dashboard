# Health Dash — project notes

A free, private iPhone app that reads Apple Health and Apple Watch data and turns it into dashboards.

## Goal

- An iPhone app that goes through my health data and builds good-looking dashboards.
- Completely free: no paid Apple Developer Program, no third-party services, no accounts.

## What we built (2026-12-28 / 29)

- **Stack:** SwiftUI + HealthKit (read-only) + Swift Charts. iOS 17+. No third-party code, no server, no ads. Never writes to Health.
- **Tabs:**
  - **Summary:** readiness, your week, daily goals, steps, distance, exercise, energy with 7-day sparklines, hourly steps, resting HR, HRV, last night's sleep, cardio fitness, recent workouts.
  - **Activity:** steps, active energy, exercise minutes, distance as bar charts; how often each goal was reached.
  - **Heart:** HR range, resting HR, HRV, walking HR, VO₂ max trend, 5 heart rate zones.
  - **Workouts:** time by activity (blocks), minutes per day/week, top two activities, full workout list with per-workout HR graph and time in zones.
  - **Sleep:** average sleep, Deep + REM share, bedtime and wake time, stacked stages, schedule, latest night timeline.
  - **Settings:** custom max heart rate.
- Every tab has D / W / M / 6M / Y ranges, touch-and-hold to read values, pull to refresh.
- Demo data mode for the Simulator.

## Version 2 progress

- [x] **1. Foundation:** SwiftData journal, Face ID lock, encrypted backup and restore, unit tests
- [x] **2. Gym log:** live logging, details on tracked workouts, rest timer, body map, strength story, records
- [x] **Added: themes** (System, Light, Dark, Trippy pixel art) and a UI polish
- [x] **Added: food log** with photos and an optional AI calorie estimate
- [ ] **3. Sports log:** cricket and badminton details, match view
- [ ] **4. Body and records:**
  - [x] Body measurements and documents (opened from Summary, because iPhone shows at most five tabs)
  - [ ] Progress photos and sick notes
- [x] **5. Lab values** read from reports on the phone, checked by me before saving
- [x] **6. Cross-data insights:** readiness, patterns between metrics, 8-week timeline, training load, year heatmap, weekly story
- [x] **Added: own look:** numbers as pixel blocks, wide type, open pages without cards, five colours
- [ ] **7. AI (optional):** OpenRouter with my own key, anonymised data, approval before every send

Rules: everything free except LLM usage; Health stays read-only; backups hold only what I log myself.

## Project layout

```
HealthDash.xcodeproj      Ready-made Xcode project (Xcode 16+)
HealthDash.entitlements   Turns on HealthKit
project.yml               Backup for XcodeGen (older Xcode)
HealthDash/
  App/                    App entry and tabs
  Models/                 Time ranges, sleep, heart zones, data types
  Journal/                Gym log models, maths, workout matching, demo logs
  AI/                     OpenRouter request and settings
  Insights/               Daily history, readiness, pattern finding, training load
  Backup/                 Encryption, backup file, backup settings
  Services/               HealthKitService (reader), DemoData, DashboardStore (app state)
  Views/Components/       Cards, charts, rings, page shell, theme
  Views/Food/             Food log and meal editor
  Views/Insights/         Readiness, week story, Insights page
  Views/Gym/              Gym logger, body map, strength dashboard
  Views/Records/          Body measurements and documents
  Views/Screens/          Overview, Activity, Heart, Workouts, WorkoutDetail, Sleep, Settings, Welcome
  Assets.xcassets/        App icon and accent colour
```

## How I got it running (free Apple Account)

1. Opened `HealthDash.xcodeproj` in Xcode.
2. Xcode › Settings › Accounts → signed in with my Apple Account.
3. Clicked the top blue **HealthDash** project (not the yellow entitlements file) → TARGETS › HealthDash → Signing & Capabilities → Team = Personal Team.
4. Plugged in the iPhone, tapped Trust, turned on Developer Mode.
5. Picked my iPhone in the top bar instead of "Any iOS Device", pressed ⌘R.
6. First run: waited for Xcode to copy and extract OS library symbols (one-time per iOS version).
7. On the iPhone: Settings › General › VPN & Device Management → Developer App → Trust.
8. Opened Health Dash → Connect Apple Health → Turn On All.

## Limits of the free setup

- App stops opening **7 days** after install. Fix: plug in, press ⌘R again. No data is lost, but **don't delete the app**: that deletes gym logs unless there's a backup.
- Max 3 apps sideloaded this way at once.
- No App Store / TestFlight (needs the paid program, about $99/year).

## Ideas to make it better

- [ ] Home Screen / Lock Screen widgets (WidgetKit)
- [ ] Export a weekly report (PDF / share sheet)
- [ ] Goals and streaks
- [ ] More metrics: mindfulness, body measurements, cycling power
- [ ] Apple Watch companion app
- [ ] More unit and snapshot tests for the HealthKit query layer

## Notes

- Bundle ID placeholder: `com.healthdash.personal.k7q2x9`. Change the last part if Xcode says it's taken.
- Heart rate zones use 220 − age; add a birthday in Health or set max HR in Settings.
- VO₂ max only appears after outdoor walks, runs or hikes with an Apple Watch.
