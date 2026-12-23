# Guardian 3 • Three-minute classroom demo

Before recording, use a test device, fictitious details and a simulated position. Turn off private notification previews. Do not show passwords, invitation codes, journey URLs or exact home locations. Get permission from anyone involved. Never send a real distress message for a demonstration.

| Time | Action | What to explain |
| --- | --- | --- |
| 0–20 s | Open Guardian, finish onboarding and switch themes. | A traveller can prepare contacts before leaving campus. |
| 20–45 s | Open Circle and add a fictional contact. Toggle its checkbox. | Local numbers stay on this device. A verified account can also pair with another account by invitation. |
| 45–65 s | Press SOS and cancel during the countdown. | Cancellation stops dispatch. A local SMS still requires the user to press Send in the phone composer. |
| 65–105 s | Start a one-minute local timer for Library. Reopen the app and show Journey. | A stored deadline survives a restart. An overdue timer cannot establish whether someone is unsafe. |
| 105–135 s | Open the map with a simulated fix. Return to Journey, mark arrival and open History. | Location sharing requires a separate choice. History keeps destinations and times without the viewer or writer credentials. |
| 135–160 s | Show Reports, then the GitHub test run. | Community reports are unverified. The app supports a local relay or a Supabase account. |
| 160–180 s | Show the cloud test results and explain the limits. | The test verified an inbox write. Remote push, SMS delivery and physical background operation need separate device tests. |

## Optional live demonstration with two accounts

Follow [Supabase setup](SUPABASE.md) using two disposable accounts. Remove all SMS selections. Pair the accounts, select the recipient and run one agreed test. Refresh Circle on the receiving device to show the new inbox entry. Start a shared trip and refresh the private viewer before and after arrival. Show the change from a timestamped fix to no location. If an operation fails, explain the failure and use the local timer demonstration.

For a demonstration without accounts, use the [LAN relay instructions](../README.md#connect-two-devices-without-email-accounts). Keep the relay isolated and use sample data.

## After the demo

Close every active trip while connected. Remove the pairing, clear device history and remove test contacts. Signing out alone leaves local data on the device. Delete disposable users in the Supabase dashboard and remove any recordings that expose credentials.
