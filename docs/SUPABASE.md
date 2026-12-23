# Guardian 3 • Cloud demo

[Project dashboard](https://supabase.com/dashboard/project/cgmbnaxiohflmyijatai) · [API health](https://cgmbnaxiohflmyijatai.supabase.co/functions/v1/guardian/health)

The Mumbai project hosts Supabase Auth, PostgreSQL and the guardian Edge Function. The Flutter app uses the public client key. Keep service keys, private signing files and passwords out of the app, repository and chat.

## Two-person test

1. Use two consenting testers. The [default mail service](https://supabase.com/docs/guides/auth/auth-smtp) only serves project team addresses. For a classroom demo the project owner can create two new test users with Auto Confirm under Authentication → Users → Add user, using controlled test addresses and unique temporary passwords. Use Sign in on each phone. Do not grant classmates project administrator access. For public registration configure custom SMTP.
2. For self-registration open Profile → Create an account. Copy the original confirmation link from the email into the app before opening it, or enter the email code if the template uses `{{ .Token }}`. Password recovery accepts a reset link or code in the same way. Sessions are stored with flutter_secure_storage.
3. A chooses Circle → Invite by email, enters B’s verified email and privately gives B the code. B chooses Accept code. Codes are single-use and expire after 24 hours. A refreshes Circle and checks B's name and address before ticking the box.
4. Deselect all SMS contacts for this test. Cancel the first SOS. Confirm B has no new alert. Let a second test count down. B can refresh Circle immediately or keep the app open for about 24 seconds. Check the time and optional map. An inbox write does not guarantee anyone saw it. Remove the pairing and confirm it vanishes on refresh.
5. A starts a live journey with a fictional destination and shares the private link with B. Refresh the browser to see the last fix and UTC time. Anyone holding the link can read it. The token may appear in browser history or infrastructure logs. Treat stale fixes as unavailable. Finish on A and refresh on B to verify that the coordinates disappear. Expired trips are hidden 30 minutes after the due time or 15 minutes after closure. Inbox entries expire after one hour and reports after one day.
6. Sign out and clear history on shared demo devices. Local contacts and active journey data are device-wide. Delete disposable test accounts through the dashboard after the demo.

## Deployment and permissions

The existing project has both migrations applied. For a fresh project, run the two files under supabase/migrations in timestamp order, enable email confirmation and deploy with `supabase functions deploy guardian --project-ref YOUR_REF --no-verify-jwt`. Override SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY with Flutter --dart-define flags for the new project. Never use a service key here.

The function handles its own authentication because health and read-only watch are public. It resolves the bearer token with Auth before allowing account operations. The service role alone can call the SQL API. Row-level security has no client policies by design. Scheduled cleanup uses pg_cron. The function returns only inbox and push counts to the sender.

## Optional device notifications

The default build uses in-app inboxes and local reminders. For remote push configure Firebase Messaging for pk.guardian.guardian with FlutterFire, enable FCM HTTP v1 and set GUARDIAN_FCM_JSON in the Supabase Edge Function secrets to a dedicated service account with permission to send FCM messages. On iOS also enable Push Notifications in Xcode, configure APNs with Firebase and sign the app. Build with `--dart-define=GUARDIAN_FCM=true` and choose Enable push on this phone in Profile. The latest registered device receives generic messages. Verify on physical phones before making delivery claims.

## Submission

Submit the source archive, Android debug APK if permitted, [report and viva guide](PROJECT.md) and a short screen recording. Show onboarding, a cancelled SOS, one test alert, a map, a closed journey, history and a report. If email accounts are unavailable, use the signed-out LAN steps in the README to demonstrate sharing and reports. Use simulated data. This classroom prototype does not dispatch emergency services.
