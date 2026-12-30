# Forgely for iOS (SwiftUI)

This is a native SwiftUI rebuild of the Forgely clickable prototype ([web version](https://forgely-usa.github.io/), source in [forgely-prototype](https://github.com/forgely-usa/forgely-prototype)). Training still saves instantly on the device. When `SUPABASE_URL` and `SUPABASE_ANON_KEY` are set, accounts and cloud sync turn on; otherwise the app stays in local-only mode.

- iOS 17+, Swift 5.9+, SwiftUI, Swift Charts, Observation
- State is saved as JSON in Application Support (`Forgely/state.json`)
- Optional Supabase backend: Sign in with Apple, Google (PKCE), and email; offline-first sync
- Bundle id placeholder: `com.forgely.app`

## Backend (Supabase)

The public repo never stores project URLs or keys. Setup steps for a new Supabase project are in [`supabase/README.md`](supabase/README.md).

- Schema and Row-Level Security: [`supabase/migrations/20261224000000_phase1.sql`](supabase/migrations/20261224000000_phase1.sql)
- Follow profile ensure: [`supabase/migrations/20261224000003_follow_profile.sql`](supabase/migrations/20261224000003_follow_profile.sql). Run it in the Supabase SQL Editor after the earlier migrations.
- In-app notifications (likes, comments, follows, new posts): [`supabase/migrations/20261224000003_notifications.sql`](supabase/migrations/20261224000003_notifications.sql). Run it after the follow-profile migration.
- Safety and moderation (reports, blocks, hidden posts, Community Guidelines, `public_profiles` table): [`supabase/migrations/20261230000000_phase5_safety_moderation.sql`](supabase/migrations/20261230000000_phase5_safety_moderation.sql). Run it after the notifications migration.
- The app reads `SUPABASE_URL` and `SUPABASE_ANON_KEY` from `Info.plist` (Codemagic injects them from environment variables when present)
- Redirect URL: `forgely://auth-callback`
- Sign in with Apple needs the capability on the App ID and a refreshed provisioning profile before TestFlight
- Discover and program pages stay browsable signed out. Starting a program, logging a workout or cardio, opening Feed, and publishing ask for an account once the backend is configured
- Splash offers **Already have an account? Sign in**. After setup, an optional account step can sync the new profile; Skip keeps Discover open without an account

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

## TestFlight via Codemagic (no Mac)

Codemagic builds the app on a cloud Mac, signs it with your App Store Connect API key, and uploads it to TestFlight. You need an approved Apple Developer Program membership first. The workflow is in [`codemagic.yaml`](codemagic.yaml).

> The app has **never been compiled for iOS** yet. GitHub didn't give this account a macOS runner, and only the model layer has been tested, on Linux. The first Codemagic build is the first real iOS compile, so it may stop on Swift compile errors. If it does, copy the errors from the build log.

1. **Sign up for Codemagic with GitHub.** Go to [codemagic.io/signup](https://codemagic.io/signup) and choose **Sign up with GitHub**, using the `forgely-usa` account. Create a team when asked, because team integrations hold the API key.
2. **Add the repository.** Click **Add application**, connect GitHub, pick `forgely-usa/forgely-ios`, and finish. Codemagic finds `codemagic.yaml` in the repo root. If it doesn't, choose the branch and click **Check for configuration file**.
3. **Create an App Store Connect API key.** In [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api), go to **Users and Access > Integrations > App Store Connect API**, click **+**, name the key (for example `Codemagic`), and give it the **App Manager** role. Click **Generate**, then **Download API Key**. The `.p8` file can only be downloaded once. Note the **Issuer ID** above the table and the key's **Key ID**.
4. **Add the key to Codemagic as a team integration.** Go to **Team settings > Team integrations > Developer Portal > Manage keys > Add key**.
   - Set **App Store Connect API key name** to `forgely_app_store_connect`. This is the placeholder name used in `codemagic.yaml` under `integrations: app_store_connect:`. If you pick another name, change it in `codemagic.yaml` to match.
   - Enter the Issuer ID and Key ID, upload the `.p8` file, and save.
5. **Register the bundle id and create the app record.**
   - Codemagic or Xcode can register `com.forgely.app` automatically. You can also add it at [developer.apple.com](https://developer.apple.com/account/resources/identifiers/list) under **Certificates, Identifiers & Profiles > Identifiers**.
   - In App Store Connect, go to **Apps > + > New App**. Choose iOS, name it **Forgely**, set the bundle ID to `com.forgely.app`, and set the SKU to something like `forgely-ios`. Apple requires this record before uploads work.
6. **Signing files (only if the build asks for them).** `ios_signing` uses an App Store profile and distribution certificate stored in Codemagic.
   - You can create them in **Team settings > codemagic.yaml settings > Code signing identities**. Use **Generate certificate** with the API key, choosing **Apple Distribution**. Then use **Fetch profiles**, or generate an App Store profile for `com.forgely.app`.
   - If nothing is stored, the build tries Codemagic's CLI automatic signing instead. That needs a secret `CERTIFICATE_PRIVATE_KEY`, an RSA 2048-bit private key. Create one on any computer with `openssl genrsa -out ios_distribution_private_key 2048`. Add it in the app's **Environment variables** as a secret in a group named `forgely_signing`, then uncomment the `groups` lines in `codemagic.yaml`.
7. **Optional: build numbers from TestFlight.** Put the app's Apple ID (App Store Connect > Apps > Forgely > **App Information**) into `APP_STORE_APPLE_ID` in `codemagic.yaml`. Each build then gets the latest TestFlight build number + 1. If it's left empty, Codemagic's increasing `$BUILD_NUMBER` is used.
8. **Run the workflow.** Click **Start new build**, choose branch `main` and workflow **Forgely iOS → TestFlight**, and start it. When it finishes, the build appears in App Store Connect under **TestFlight** after Apple finishes processing, usually within 5–30 minutes. Add yourself as an internal tester, then install it with the TestFlight app on your iPhone.

What the workflow does:

1. Shows the Xcode version (latest).
2. Runs `xcodegen generate`.
3. Runs the unit tests on a simulator.
4. Sets up App Store signing.
5. Sets the build number and the marketing version (0.1, then 0.1.1, and so on).
6. Runs `xcode-project build-ipa`.
7. Uploads to App Store Connect with `submit_to_testflight: true`. It does not submit to App Store review.

Upload requirements already in the project:

- **App icon:** a single 1024×1024 icon with no alpha channel, in `AppIcon.appiconset`.
- **Info.plist:**
  - `CFBundleDisplayName` is `Forgely`.
  - `ITSAppUsesNonExemptEncryption` is `NO`, so TestFlight won't ask about encryption.
  - The launch screen uses `UILaunchScreen` with `LaunchBackground` and `LaunchLogo`.
  - The app is portrait only.
- **Version:** starts at 0.1 in the project. Each Codemagic upload also sets the version from the build number. Build 13 is **0.1**, 14 is **0.1.1**, through 22 as **0.1.9**, then 23 is **0.2**. The build number still will not go below 10. `VERSION_BASE_BUILD` in `codemagic.yaml` is 13, the first build on this scheme. The mapping lives in `scripts/marketing-version.sh` (`bash scripts/marketing-version.sh --self-check`).
- **Privacy strings:** none. Profile and feed photos use the system photo picker, which does not need a camera or photo-library permission. The app still does not use location, notifications, or HealthKit.

Before a public release, replace the sample data and the placeholder payout and checkout screens with real services. You'll also need a privacy policy.

## What's in the app

- **Onboarding:** splash, then one setup for everyone (name and a required `@username`, goal, experience, an **About you** step, how many days and what equipment, diet and allergies). The username is checked live for format and availability. Returning users can sign in on the splash screen; if that account is already set up, Forgely opens Today. After Food, signed-out phones with cloud accounts configured get an optional **Save your progress** step. Skip still lets you browse Discover first. New accounts start on the program’s Monday–Sunday order. It ends with suggested programs. Creator is an upgrade from **The Forge**, not a separate account.
- **Tabs:** Today, Discover, Feed, The Forge, You. Feed is the center tab. Nothing was removed from the previous four; The Forge was added between Feed and You.
  - **Today:** the session mapped to today's real calendar weekday, a week ring, and meals with eaten check-offs. A later weekday stays preview only. A missed earlier session can still be logged from This week. A rest day stays a rest day and previews the next session.
  - **Workouts:** set logging with previous bests, a typed weight, reordering lifts, a rest timer, PR detection, and a celebration screen that can share to the feed. After a session, **Share Workout** (and **Share PR** when a record landed) opens a 9:16 card for Instagram Stories, TikTok, or the system share sheet.
  - **Share cards:** New PR, finished workout, meal prep, and end-of-program recap. Each launch shows only the cards that match that surface: a finished workout offers Workout (and New PR when a record landed), Profile Stats offers New PR and Workout, meals offer Meal Prep, and a program page offers Recap. The type switcher hides when only one card applies. Toggle a bold dark card or a transparent overlay, optionally composite a photo, and export a 1080×1920 PNG on the phone. More and the Instagram Story fallback open the system share sheet with that PNG file.
  - **Week and day views, and recipes:** each recipe has a servings scaler.
  - **Discover:** built-in catalog programs plus live public programs from the community, with search, goal filters, creator attribution, program detail, and a checkout confirmation. Any signed-in lifter can publish a free program. **Find lifters** searches cloud users by `@username` or display name.
  - **Feed:** communities you own or joined sit in a row at the top, with Find to join another. When signed in, Feed shows posts from people you follow plus your own posts. If you are not following anyone yet, Feed asks you to find and follow lifters. Local-only builds keep the program feed. Kudos, comments, hide and block, and a photo on your own posts still work. Signed-in photo posts upload to the `post-photos` Storage bucket so followers can see them. A bell in the top-right opens the in-app notifications feed for likes, comments, follows, and new posts.
  - **Notifications:** Today and Feed share a bell with an unread badge. The feed lists each actor, a sentence such as “@nk23 liked your post”, and a relative time. Tapping a follow opens that lifter’s profile; tapping a like, comment, or post opens the post. Mark all read is on the inbox. Reminder toggles stay under You → Settings → Notifications.
  - **The Forge:** My programs and Build a program. A Public toggle publishes a program to the profile Programs tab and Discover, and Unpublish makes it private again. Non-creators also see Become a creator. After the upgrade: Dashboard, Earnings, Creator settings, and the public storefront preview. A published program’s community is opened from its row or from Feed.
  - **You:** one profile. Photo, name, username, bio, and live follower / following counts stay in the header. Posts, Stats, and Programs sit in tabs under the header. Account, appearance, notifications, body stats, sharing, edit setup, and reset live behind the gear button. No program builder and no community list.
  - **Shopping list:** opened from Today’s meals or the week view. Same list as before: aisles, check-offs, add and remove. It is not a tab.
  - **Profile details on You:**
    - body stats card
    - weight log table, with change from the previous entry, add for any past date, and delete
    - weight chart
    - Epley estimated-1RM strength charts for bench, squat, deadlift and overhead press, with a lift picker, recent top sets and a log form
    - logged workout sets merged in automatically
    - sample history that is flagged and can be cleared
    - personal records, appearance, notifications, edit setup and reset
    - Today’s plan can set a repeating morning reminder for that day’s split. It defaults to 7:00 and stays on this phone.
    - the training week is edited from Today’s progress tile, on the week screen
    - profile photo, stored on this phone
- **You:** one profile. There is no athlete/creator tab switch. **Become a creator** lives on The Forge and unlocks pricing, Discover, the dashboard, and earnings.
- **Creator tools** (after the upgrade, on The Forge): dashboard, programs, and earnings. Replies and announcements stay on the community screen for a program you own. The gold Creator badge stays.
  - **Setup:** five steps covering profile, goals and specialties, style and audience, the payout placeholder, and review. Finishing returns to The Forge.
  - **Dashboard:** sample stats and a weekly revenue chart.
  - **Programs:** a multi-program builder (sessions, exercises, exercise library, optional meals you write yourself, price for creators, free preview, discount code), publish and unpublish, duplicate and delete. A program can be published with no meals. A free program from a lifter shows on their profile, not in Discover. Creators can set a price, and their programs are featured in Discover.
  - **Community:** replies and pinned announcements, opened from Feed or from a published program on The Forge.
  - **Earnings:** sample sales and payouts.

## Sample data and placeholders

- Creators, lifters, programs, recipes and feed posts are fictional. They come from the web prototype's `data.ts` and live in `Forgely/Resources/SampleData.json`.
- The Profile charts start with 6 weeks of **sample** weight history and 6 sample sets for each lift. These are tagged "Sample", drawn as hollow points, and can be removed with "Clear sample data".
- If saved state has no body stats yet, it falls back to defaults: Prefer not to say, 175 cm, 75 kg.
- Creator setup adds an **Iron Basics** sample program. Dashboard numbers, sales and payouts are generated sample figures.
- Checkout records the unlock locally and charges nothing. The payout account is a placeholder that collects no bank, card or tax details.
- Profile photos and feed photos are saved as compressed JPEGs in Application Support, not inside the JSON. Reset this phone deletes them. Signed-in feed photos also upload to Supabase Storage after [`supabase/migrations/20261224000002_feed_photos_profile.sql`](supabase/migrations/20261224000002_feed_photos_profile.sql) is applied. Meal photos and the system fonts are still not ported. The web build uses the Outfit and Bricolage Grotesque fonts.
- Appearance (You) can switch the accent, including the original Ember orange, and choose System, Light, or Dark. Dark is the default.

## CI

- **`.github/workflows/linux.yml`** runs on every push to `main` on Ubuntu. It turns any `*.b64` asset into its PNG, then runs the unit tests (Epley, conversions, validation, persistence and migration, the training week, the store, and creator stats parity with the web build) against the model layer with `scripts/linux-tests.sh`. You can run that script locally with any Swift 5.9+ toolchain.
- **`.github/workflows/ios.yml`** runs on macOS. It regenerates the project with XcodeGen, then builds and tests the full app in the iOS Simulator (`xcodebuild test`). It also captures demo screenshots with the `-demo <scene>` launch argument into `docs/screenshots/` and commits them back. Start it manually from the Actions tab. GitHub hadn't assigned a macOS runner to this new account when the repo was set up, so it isn't triggered on push yet.
- `Forgely.xcodeproj` is committed. It was generated by XcodeGen 2.47.0 from `project.yml`.
