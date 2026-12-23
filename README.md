# Guardian 3.0 – Personal Safety Network

**MUET · Software Engineering · SW327 Mobile Application Development**

Guardian helps a traveller choose trusted contacts, share a live journey and check in on arrival. The Flutter app targets Android and iOS. A contact can follow a private link from a browser.

<img src="docs/Welcome.png" width="30%" alt="Onboarding"> <img src="docs/Home.png" width="30%" alt="Home"> <img src="docs/Dark.png" width="30%" alt="Night theme">

Flutter renders with test data. **Classroom prototype.** Do not rely on Guardian for emergency response. Use consenting test contacts for demonstrations.

## Choose a mode

| Capability | Signed out | Signed in to Supabase |
| --- | --- | --- |
| Onboarding, dark mode, map, countdown, local contacts, check-in timer, history | Included | Included |
| Invitations | SMS draft requesting consent | Also email-bound single-use pairing codes |
| Profiles | Device display name | Also email verification, password reset and account name |
| Live links, optional background updates and reports | Run the included Python relay | Supabase Postgres and Edge Functions |
| SOS recipients | Manually confirmed text drafts | Also verified pairs with an in-app inbox and optional FCM |

The default app starts in local mode. Sign in under Profile to use the [deployed Supabase backend](docs/SUPABASE.md). Only the client URL and publishable key are bundled. The default email service is limited to project team addresses. Device push needs separate credentials. The older Firebase backend is archived in Git history and the v2 files in this tree are unused by the current app.

## Quick tour

- Swipe through onboarding, then use the profile icon to save the name included in your SOS texts. The moon icon switches between light and dark mode.
- Open Circle to request consent with the envelope icon. An SMS request does not establish a cloud pairing. Select who should receive your alerts.
- Tap SOS. Cancel during the five-second countdown to send nothing. Leaving the app during the countdown also cancels. Continuing in cloud mode requests alerts for ticked paired contacts. SMS always requires manual confirmation.
- Open the map to pan, zoom and recenter. GPS permissions and internet are needed for your position and map tiles respectively. Tile requests disclose the viewed area to OpenStreetMap.
- In Journey choose a destination and duration. A local timer needs no network. Live sharing needs a relay or cloud account. Background GPS is off by default for each trip. It can increase battery use. Reopening a previously enabled active trip resumes tracking where the OS permits.
- Find the last 50 ended trips under Journey → History. Clear history there. The device history stores destinations and timestamps without a GPS trail or link credentials.

## Run the app

Use Flutter 3.50.4 with Dart 3.14.4, Android Studio with JDK 21 and Android SDK platform 36, or a Mac with Xcode and the iOS 15+ simulator. On a physical iPhone select a development team in Runner's Signing & Capabilities panel. The project contains no signing credentials.

```sh
flutter doctor
flutter pub get
flutter devices
flutter run
```

In **Circle**, add a test mobile number. Edit, call or remove using the icons. Ticked contacts appear in the SOS composer. Tap **SOS**, let the countdown finish with no paired recipients selected, check the message and select a person. Press Send in the system composer for each intended recipient. Close or discard the draft to demonstrate without sending. The app cannot confirm delivery. Use a physical phone with text service for this test.

GPS is optional for SOS. If denied, the app still offers the message without coordinates. For a one-time position, use **Share current location**. Confirm there is a map link before sending. **Journey → Start local timer** needs no server. Grant notification permission and choose one minute for a demo. The app shows overdue check-ins on reopening. OS reminders can arrive late, be silenced or be lost on reboot. No automatic escalation occurs.

## Connect two devices without email accounts

The included Python 3.10+ server needs no packages. Use a trusted classroom LAN and simulated data only. On Windows double-click **start-demo.cmd** or use PowerShell from the project directory.

```powershell
$env:HOST="0.0.0.0"
py -3 server/app.py
```

On macOS or Linux run `HOST=0.0.0.0 python3 server/app.py`. Keep the terminal open. Stop with Ctrl+C. Without HOST the server listens only on localhost.

1. On the same Wi-Fi, enter the computer's LAN origin in the top-right settings button on both phones, for example `http://192.168.1.20:8080`. Replace the address with the PC's IPv4 address from `ipconfig`. The Android emulator can reach the host at `http://10.0.2.2:8080`, but other phones need the LAN address. For iOS use a reachable HTTPS origin if local HTTP is restricted.
2. Select **Journey**, enter a public destination, select a duration and tap **Start live journey**. Confirm sharing and allow GPS. Keep Guardian visible unless you opt into background GPS. Choose **Copy private link** or **Text journey link** and open it on the second device.
3. Move the simulator location. The browser should show an updated timestamp and a link to Google Maps. With background GPS off, locking or backgrounding pauses updates. With it on, the OS can still suspend or stop updates. A stale warning appears after a minute without an update. Return to Guardian and choose **I arrived safely**. The viewer should see the arrival and the map link should disappear.
4. On **Reports**, select a concern and add a public landmark. Confirm posting and refresh on the other device. The latest 50 unverified reports from the past day appear. Avoid personal or identifying details.

## Verification and packaging

```sh
dart analyze
flutter test
python3 -m unittest discover -s server
npm --prefix supabase ci
npm --prefix supabase test
flutter build apk --debug
# macOS with Xcode
flutter build ios --simulator --debug
```

The APK is written to `build/app/outputs/flutter-apk/app-debug.apk`. The debug APK includes ARM64, ARMv7 and x86-64 libraries. Run **Guardian verification** under Actions for an Android APK and an iOS simulator archive. The workflow also runs on pushes to the verification branch. See the [three-minute demo](docs/DEMO.md). Debug signing is for demonstrations. Store distribution requires production signing, privacy review and a hardened server.

Read [Project report and viva guide](docs/PROJECT.md) for architecture, course alignment, failure cases and test scenarios.
