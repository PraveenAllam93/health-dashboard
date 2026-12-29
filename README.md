# Health Dash

A free, private iPhone app that reads your Apple Health and Apple Watch data and turns it into dashboards.
SwiftUI + HealthKit + Swift Charts only. No third-party code, no account, no server, no ads, and it never writes to Health.

## What you get

- **Summary**: today's Activity rings, steps, distance, exercise and energy (with 7-day sparklines), hourly steps, resting heart rate, HRV, last night's sleep, cardio fitness, recent workouts and a few plain-English insights for the week.
- **Activity**: steps, active energy, exercise minutes and distance as bar charts, plus how often you closed each ring.
- **Heart**: heart rate range, resting heart rate, HRV, walking heart rate, VO₂ max trend and your five heart rate zones.
- **Workouts**: time by activity (donut), minutes per day/week, a closer look at your top two activities (for example cricket and cycling), and every workout. Tap one for its heart rate graph and time in each zone.
- **Sleep**: average time asleep, Deep + REM share, average bedtime and wake time, stacked sleep stages, your sleep schedule and a timeline of the latest night.
- Every tab has **D / W / M / 6M / Y** ranges. Touch and hold any chart to read exact values. Pull down to refresh.
- **Demo data** for the Simulator (which has no Health data) or to try it before connecting.

## What you need (all free)

- A Mac with **Xcode 16 or newer** (free in the Mac App Store).
- An iPhone on **iOS 17 or newer** and a USB cable for the first install.
- Your normal **Apple Account**. You do **not** need the paid Apple Developer Program: Apple's capability table lists HealthKit as available to free accounts.

## Install on your iPhone

1. Unzip the folder and double-click **HealthDash.xcodeproj**.
2. In Xcode, open **Xcode › Settings › Accounts**, press **+**, choose **Apple Account** and sign in.
3. In the left sidebar click the blue **HealthDash** project, then the **HealthDash** target, then **Signing & Capabilities**.
   - Leave **Automatically manage signing** on.
   - Set **Team** to **Your Name (Personal Team)**.
   - If Xcode says the bundle identifier isn't available, change its last part (`k7q2x9`) to anything else, for example `healthdash2025`.
   - You should see **HealthKit** listed. If not, press **+ Capability** and add **HealthKit**.
4. Plug in your iPhone, unlock it and tap **Trust** when it asks.
5. Turn on **Developer Mode** on the iPhone: **Settings › Privacy & Security › Developer Mode**, then restart when asked. (The switch appears after the iPhone has been connected to Xcode once.)
6. At the top of Xcode, pick your iPhone as the run destination and press **Run** (▶ or ⌘R).
7. The first time, the iPhone may say the developer isn't trusted. Open **Settings › General › VPN & Device Management**, tap your Apple Account and tap **Trust**. Then open Health Dash.
8. Tap **Connect Apple Health** and turn on the categories you want it to read (**Turn On All** is simplest).

After the first install you can also run it over Wi-Fi: in Xcode open **Window › Devices and Simulators** and tick **Connect via network**.

## Limits of a free Apple Account

- **The app stops opening after 7 days.** Connect the iPhone and press Run in Xcode again. It takes a minute and you lose nothing, because the app reads everything fresh from Apple Health.
- You can have at most **3 apps** installed this way at the same time.
- You can't put it on the App Store or TestFlight (that needs the paid program).

## Try it in the Simulator

Pick any iPhone simulator at the top of Xcode, press Run, then tap **Explore with demo data**.

## If something looks empty

- **Blank charts**: open the Health app, tap your profile picture, then **Apps › Health Dash**, and turn the categories on.
- **No VO₂ max**: Apple Watch only estimates it during outdoor walks, runs or hikes.
- **Heart rate zones look off**: zones use 220 minus your age. Add your birthday in the Health app, or set your own max heart rate in the app's Settings (gear icon).
- **"iOS version not supported" in Xcode**: update Xcode so it knows your iPhone's iOS version.
- **Older Xcode (15 or earlier)**: the project file needs Xcode 16. Install XcodeGen (`brew install xcodegen`), run `xcodegen` in this folder, then open the new project.

## Project layout

```
HealthDash.xcodeproj      Ready-made Xcode project (Xcode 16+)
HealthDash.entitlements   Turns on HealthKit
project.yml               Backup for XcodeGen
HealthDash/
  App/                    App entry and tabs
  Models/                 Time ranges, sleep, zones, data types
  Services/               HealthKit reader, demo data, app state
  Views/Components/       Cards, charts, rings, page shell
  Views/Screens/          Summary, Activity, Heart, Workouts, Sleep, Settings, Welcome
  Assets.xcassets/        App icon and accent colour
```
