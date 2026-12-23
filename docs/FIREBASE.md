> Historical v2 instructions only. Guardian 3 uses [Supabase](SUPABASE.md). Do not deploy this legacy stack for v3.

# Guardian 2.0 • Firebase setup

The standard Android APK uses local mode. Building the cloud version requires an authorized Firebase project and separate client registration for each platform. The cloud server implements the same journey protocol as the local Python relay plus authenticated profiles, invitations and alerts. A signed-in verified user uses the cloud host automatically. The app never sends Firebase identity tokens to the editable local relay address.

## Prepare a dedicated project

Use a new, dedicated project. The supplied rules block all direct Firestore client traffic, and the Hosting configuration owns the project's default site. Deploying them over an existing application could break that application.

1. Enable Email/Password in Firebase Authentication. Create the default Firestore database in Native mode. Enable Cloud Messaging and the FCM HTTP v1 API.
2. Review costs first. Functions deployment requires Blaze billing. Set budget alerts. No paid services were activated while packaging this code.
3. Install Node 22, Flutter 3.50.4, the Firebase CLI and FlutterFire CLI. Use your own project ID in place of PROJECT_ID. Never paste private keys into chat or into the app.
4. Run the following commands from the project directory. For iOS use a Mac with Xcode. For Windows development use just android in the platforms option.

```sh
firebase login
dart pub global activate flutterfire_cli
flutter pub get
flutterfire configure --project=PROJECT_ID --platforms=android,ios
npm --prefix functions ci
```

Use the application identifier `pk.guardian.guardian` for each target. Preserve the hosting rewrites, functions source and database rules in firebase.json if FlutterFire adds platform entries. Verify that android/app/google-services.json is processed by the Google Services Gradle plugin and ios/Runner/GoogleService-Info.plist is in Runner's Copy Bundle Resources. The app uses the native default project via Firebase.initializeApp(). Client settings are excluded from Git. Use the same project for the server and both mobile apps.

5. In Xcode set the team, enable Push Notifications, and check Background Modes for location updates and remote notifications. Use the correct development or distribution signing profile. Upload the APNs key to the Firebase console for iOS messaging. Keep Firebase delegate swizzling enabled. Never place APNs keys or service account credentials in this repository.
6. The deployed function uses the default Admin SDK credentials. Its runtime identity needs Firestore read/write, Firebase Auth user lookup for token revocation checks and FCM send access. The HTTP endpoint accepts public network traffic and verifies user identity in the handler, except for view-only private journey links.

## Verify and deploy

Run the test suite with the local Firestore emulator and Java 21. It uses a dedicated demo project and a simulated FCM sender.

```sh
firebase emulators:exec --project demo-guardian --only firestore "npm --prefix functions test"
```

Only after project ownership, billing and the target have been checked, publish the server and build the Firebase-enabled app.

```sh
firebase deploy --project PROJECT_ID --only functions:guardian,hosting,firestore:rules
flutter run --dart-define=GUARDIAN_FIREBASE=true
flutter build apk --debug --dart-define=GUARDIAN_FIREBASE=true
```

The default hosting URL is https://PROJECT_ID.web.app. The app uses /api/ for requests. Keep that origin and the /api/** rewrite together. On iOS run the same Flutter command with a signed physical device. If the profile still shows Local mode, check the build flag, native configuration and selected Firebase project.

**Retention** — Enable a Firestore TTL policy for the timestamp field deleteAt on each collection group trips, invites, inbox and reports. TTL deletion is asynchronous and can incur charges. The server filters expired records even before deletion. Without these policies expired documents remain in storage. Profiles, pairings and device registrations are persistent until changed or removed.

## Two-phone acceptance test

Use two consenting adults, test accounts and simulated coordinates. Tell both people this is a drill before sending anything.

1. Sign up on both devices, verify email, refresh verification, set display names and opt into notifications on the recipient's phone.
2. On the sender, choose Circle → Invite by email. Enter the verified email of the recipient. Deliver the private code using the email draft or copy button. A code is valid once for 24 hours.
3. On the recipient, choose Circle → Accept code. On the sender, refresh Circle, verify the paired email and tick that recipient. Pairing is directional. The recipient can leave.
4. Tap SOS and cancel. Confirm no alert appeared. Repeat and let the timer finish. Confirm the inbox entry arrives and the device receives a push when backgrounded. Lock-screen pushes contain no names or coordinates. Open the alert map if a position was available. A queued push is not proof of receipt. An inbox entry expires after an hour.
5. Start a shared journey with background GPS enabled. Send the link privately. Confirm movement timestamps while the app is backgrounded. Disable background updates, reopen the app, then mark arrival and check that the viewer no longer shows coordinates. Test denied permissions, a lost connection, stale fixes and force-closing the process.
6. Post a test report and refresh from the second device. Revoke the pairing and verify that a later SOS cannot reach the former recipient. Sign out and delete test data.

## Limitations before a public release

Run physical device tests for both operating systems, restrict abuse with App Check and additional rate limits, add moderation and account deletion, configure monitoring and consent/retention policies, and perform a security and privacy review. Do not rely on the app as an emergency dispatch service.

## References

- [FlutterFire configuration](https://firebase.google.com/docs/flutter/setup)
- [Password authentication](https://firebase.google.com/docs/auth/flutter/password-auth)
- [FCM and APNs](https://firebase.google.com/docs/cloud-messaging/flutter/get-started)
- [Functions deployment](https://firebase.google.com/docs/functions/get-started)
- [Firestore TTL](https://firebase.google.com/docs/firestore/ttl)
