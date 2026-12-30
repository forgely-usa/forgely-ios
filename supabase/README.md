# Forgely Supabase (Backend Phase 1)

This folder holds the database schema for accounts, private training data, and published programs. The iOS app talks to Supabase with the public client key only. Never put the service-role or secret key in the app, Codemagic logs, or this public repo.

## One-time setup (Matt)

### 1. Create the project

1. Open [https://supabase.com/dashboard](https://supabase.com/dashboard) and create a project (any region close to your testers).
2. Wait until the project is healthy.
3. Go to **Project Settings → API**. Copy:
   - **Project URL** → this is `SUPABASE_URL` (looks like `https://xxxx.supabase.co`)
   - **Publishable key** (`sb_publishable_...`) **or** the legacy **anon public** key → this is `SUPABASE_ANON_KEY`. Either format works. The newer publishable key is not a JWT, so the app sends it only in the `apikey` header.

Do **not** copy the `service_role` or `sb_secret_...` key into the iOS app or Codemagic environment used by the client build.

### 2. Run the migration

1. In the dashboard, open **SQL Editor → New query**.
2. Paste the full contents of [`migrations/20261224000000_phase1.sql`](migrations/20261224000000_phase1.sql).
3. Click **Run**. The script is idempotent, so running it again is safe.
4. Open a new query, paste [`migrations/20261224000001_phase1_social.sql`](migrations/20261224000001_phase1_social.sql), and run it. That follow-up is also idempotent.
5. Open a new query, paste [`migrations/20261224000002_feed_photos_profile.sql`](migrations/20261224000002_feed_photos_profile.sql), and run it. That adds feed photo storage, `posts.image_path`, `profiles.share_stats`, and `public_profile_stats`. It is also idempotent.
6. Open a new query, paste [`migrations/20261224000003_follow_profile.sql`](migrations/20261224000003_follow_profile.sql), and run it. That lets Follow create the signed-in user's `profiles` row before inserting into `follows`, so the first follow works even if a full cloud sync has not finished. It is also idempotent.
7. Open a new query, paste [`migrations/20261224000003_notifications.sql`](migrations/20261224000003_notifications.sql), and run it. That adds `public.notifications`, row-level security so each person only sees their own inbox, and triggers that create a row when someone likes or comments on your post, follows you, or (if you follow them) publishes a post. It is also idempotent. Until this script is applied, the iOS notifications feed stays empty instead of showing an error.
8. Open a new query, paste [`migrations/20261230000000_phase5_safety_moderation.sql`](migrations/20261230000000_phase5_safety_moderation.sql), and run it. That adds reports, blocks, hidden posts, Community Guidelines acceptance, and replaces the `public_profiles` view with a real table kept in sync by a trigger. It is also idempotent. Until this script is applied, hide and block stay on the phone and reporting shows a clear error instead of crashing.

You should see tables: `profiles`, `programs`, `workout_logs`, `cardio_logs`, `exercise_orders`, `body_metrics`, `entitlements`, `follows`, `posts`, `post_likes`, `post_comments`, `notifications`, `reports`, `blocks`, `hidden_posts`, `public_profiles`. You should also see the `post-photos` Storage bucket, and the `is_username_available` / `search_users` / `public_profile_stats` functions.

### 3. Enable Apple, Google, and Email

**Authentication → Providers**

- **Email**: enable. For TestFlight you can leave “Confirm email” on; the app tells the user to check their inbox when confirmation is required.
- **Apple**: enable. For native Sign in with Apple, add the iOS bundle id `com.forgely.app` as a Client ID (Services ID is only needed for web). Paste the Apple **secret** only if you also support web OAuth; native ID-token sign-in uses the Apple identity token.
- **Google**: enable. Create an OAuth client in Google Cloud Console (iOS or Web, depending on the Supabase Google provider form). Paste the Client ID and Client Secret into Supabase.

**Authentication → URL configuration**

- Site URL can stay as the default for now.
- Add this Redirect URL exactly:

  `forgely://auth-callback`

### 4. Add keys in Codemagic

In the Codemagic app for `forgely-ios`, open **Environment variables** and add:

| Name | Secret? | Value |
| --- | --- | --- |
| `SUPABASE_URL` | no | Project URL from step 1 |
| `SUPABASE_ANON_KEY` | yes | Publishable key (`sb_publishable_...`) or legacy anon public key from step 1 |

The workflow injects these into `Info.plist` at build time when they are present. If they are missing, the app stays in **local-only** mode and does not crash.

### 5. Sign in with Apple (Apple Developer + Codemagic)

1. [developer.apple.com](https://developer.apple.com/account/resources/identifiers/list) → Identifiers → `com.forgely.app` → enable **Sign in with Apple**.
2. Recreate or refresh the App Store provisioning profile so it includes the Sign in with Apple entitlement. In Codemagic: **Code signing identities → Fetch profiles**, or let CLI automatic signing recreate the profile after the App ID change.
3. Rebuild. The Xcode target already has the entitlement and the `forgely://` URL scheme.

Until the profile includes Sign in with Apple, a signed device/TestFlight build can fail at install or at the Apple sign-in sheet. Simulator builds with signing disabled still compile.

### 6. Local Xcode (optional)

To hit your project from a Mac build, set the same two values in `Forgely/Info.plist` **or** as Xcode build settings `SUPABASE_URL` and `SUPABASE_ANON_KEY`. Leave them empty to keep local-only mode.

## What Phase 1 stores

| Table | Who can read | Who can write |
| --- | --- | --- |
| `profiles` | the signed-in user | the signed-in user |
| `programs` | owner, or anyone if `is_public` | owner |
| `workout_logs`, `cardio_logs`, `exercise_orders`, `body_metrics` | owner | owner |
| `entitlements` | owner (read) | nobody from the app (Phase 2 server writes) |
| `public_profiles` | anyone (public fields only: id, handle, display_name, bio, is_creator) | nobody (table kept in sync from `profiles` by a trigger) |
| `reports` | the reporter | the reporter can insert their own rows |
| `blocks` | the blocker | the blocker can insert/delete their own rows |
| `hidden_posts` | the owner | the owner can insert/delete their own rows |
| `follows` | signed-in users | follower can insert/delete their own follows |
| `posts`, `post_likes`, `post_comments` | signed-in users | author / liker / commenter for their own rows |
| `notifications` | the recipient | recipient can set `read_at`; inserts come from triggers |
| `post-photos` Storage bucket | anyone can read | owner writes `{user_id}/{post_id}.jpg` |
| `public_profile_stats(target)` | anyone, if `share_stats` is on | nobody (security definer RPC) |

`is_username_available(candidate)` is a security-definer RPC granted to `anon` and `authenticated`. It never returns private profile columns, and it treats the caller's current handle as available.

A trigger on `auth.users` inserts a `profiles` row at sign-up. The app also upserts the profile on first sync.

Account deletion calls `public.delete_own_account()`, which deletes `auth.users` for `auth.uid()` and cascades.

## Phase 2

`entitlements` is the plug-in point for StoreKit 2 and Stripe Connect. Do not grant the iOS anon/authenticated roles insert on that table; verify receipts on a server with the service role.
