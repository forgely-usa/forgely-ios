# Forgely for iOS (SwiftUI)

This is a native SwiftUI rebuild of the Forgely clickable prototype ([web version](https://forgely-usa.github.io/), source in [forgely-prototype](https://github.com/forgely-usa/forgely-prototype)). It runs entirely on the device, with fictional sample data and no backend.

- iOS 17+, Swift 5.9+, SwiftUI, Swift Charts, Observation
- State is saved as JSON in Application Support (`Forgely/state.json`)
- Bundle id placeholder: `com.forgely.app`

## Run it on your Mac

1. Install Xcode 15 or later from the Mac App Store. CI uses Xcode 16. Open Xcode once so it can install its components.
2. Clone the repo:
   ```sh
   git clone https://github.com/forgely-usa/forgely-ios.git
   cd forgely-ios
   ```
3. Open `Forgely.xcodeproj` (double-click it, or run `open Forgely.xcodeproj`).
4. Select the **Forgely** target, then open **Signing & Capabilities**. Keep **Automatically manage signing** on and pick your **Team**. A free Apple ID works for running on your own phone. If Xcode says the bundle id is taken, change `com.forgely.app` to something unique, such as `com.yourname.forgely`.
5. In the toolbar, choose an iPhone simulator (for example iPhone 15) or your connected iPhone. A real phone needs Developer Mode turned on under Settings > Privacy & Security.
6. Press **Run** (⌘R). To run the unit tests, press ⌘U.

The project file is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). You only need XcodeGen if you change the target structure: run `brew install xcodegen && xcodegen generate`. Adding Swift files inside `Forgely/` in Xcode works as usual.

## TestFlight and the App Store

Running on a simulator, or on your own phone with a free Apple ID, needs no paid account. A free-account build expires after 7 days. TestFlight and App Store distribution need the paid Apple Developer Program, which costs $99 a year: [developer.apple.com/programs](https://developer.apple.com/programs/).

After you enroll:

1. Create the app in App Store Connect with your final bundle id.
2. In Xcode, choose **Product > Archive**, then **Distribute App > App Store Connect**.
3. Add testers in TestFlight.

Before a public release, replace the sample data and the placeholder payout and checkout screens with real services. You'll also need a privacy policy.

## What's in the app

- **Onboarding:** splash, a role choice (lifter or creator), and lifter onboarding. Onboarding covers name, goal, experience, an **About you** step (gender, height and weight with validation and an imperial/metric toggle), schedule and equipment, and diet and allergies. It ends with suggested programs.
- **Athlete tabs:**
  - **Today:** the session, a week ring, and meals with eaten check-offs.
  - **Workouts:** set logging with previous bests, a rest timer, PR detection, and a celebration screen that can share to the feed.
  - **Week and day views, and recipes:** each recipe has a servings scaler.
  - **Discover:** sample programs plus published creator programs, with program detail and a checkout confirmation.
  - **Feed:** kudos, comments, hide and block.
  - **Grocery:** the list is built from the week's meals, with aisles, check-offs, add and remove.
  - **Profile:**
    - body stats card
    - weight log table, with change from the previous entry, add for any past date, and delete
    - weight chart
    - Epley estimated-1RM strength charts for bench, squat, deadlift and overhead press, with a lift picker, recent top sets and a log form
    - logged workout sets merged in automatically
    - sample history that is flagged and can be cleared
    - personal records, notifications, edit setup and reset
- **Lifter Profile:** there are no Creator studio or Sales and payouts links. The "Switch to creator view" card stays, so a creator in athlete view can get back.
- **Creator mode:** a teal theme with the gold Creator badge.
  - **Setup:** five steps covering profile, goals and specialties, style and audience, the payout placeholder, and review.
  - **Dashboard:** sample stats and a weekly revenue chart.
  - **Programs:** a multi-program builder (sessions, exercises, exercise library, a 7-day meal plan, recipe, price, free preview, discount code), publish and unpublish, duplicate and delete.
  - **Community:** replies and pinned announcements.
  - **Earnings:** sample sales and payouts.
  - **Profile:** Creator settings, a storefront preview, and the switch back to athlete view.

## Sample data and placeholders

- Creators, lifters, programs, recipes and feed posts are fictional. They come from the web prototype's `data.ts` and live in `Forgely/Resources/SampleData.json`.
- The Profile charts start with 6 weeks of **sample** weight history and 6 sample sets for each lift. These are tagged "Sample", drawn as hollow points, and can be removed with "Clear sample data".
- If saved state has no body stats yet, it falls back to defaults: Prefer not to say, 175 cm, 75 kg.
- Creator setup adds an **Iron Basics** sample program. Dashboard numbers, sales and payouts are generated sample figures.
- Checkout records the unlock locally and charges nothing. The payout account is a placeholder that collects no bank, card or tax details.
- Not ported yet: photo uploads (profile, meal and progress photos) and the system fonts. The web build uses the Outfit and Bricolage Grotesque fonts.

## CI

- **`.github/workflows/linux.yml`** runs on every push to `main` on Ubuntu. It turns any `*.b64` asset into its PNG, then runs the 13 unit tests (Epley, conversions, validation, persistence and migration, the store, and creator stats parity with the web build) against the model layer with `scripts/linux-tests.sh`. You can run that script locally with any Swift 5.9+ toolchain.
- **`.github/workflows/ios.yml`** runs on macOS. It regenerates the project with XcodeGen, then builds and tests the full app in the iOS Simulator (`xcodebuild test`). It also captures demo screenshots with the `-demo <scene>` launch argument into `docs/screenshots/` and commits them back. Start it manually from the Actions tab. GitHub hadn't assigned a macOS runner to this new account when the repo was set up, so it isn't triggered on push yet.
- `Forgely.xcodeproj` is committed. It was generated by XcodeGen 2.47.0 from `project.yml`.
