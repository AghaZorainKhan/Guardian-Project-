# Guardian — project report and viva guide

## Problem and objective

A student leaving campus at night may need help quickly. Typing a destination, describing an unfamiliar street and finding a number under pressure takes time. Guardian prepares messages for a predefined circle and gives a contact a browser view of the latest shared position and expected check-in. Travellers decide when sharing starts and ends.

## SW327 alignment

MUET's [Software Engineering course scheme](https://sw.muet.edu.pk/syllabus.php) lists Mobile Application Development in semester six. The [published SW327 outline](https://sw.muet.edu.pk/downloads/curriculum-updated.pdf) includes platform architecture, built-in apps, persistence, HTTP, maps, location and a project. Flutter and Dart are project choices. No claim is made that every laboratory exercise is a project requirement.

| Course topic | Implementation and demonstration |
| --- | --- |
| Mobile UI and lifecycle | Material navigation, dialogs, conditional views and foreground resume handling in lib/main.dart |
| Intents and platform APIs | Android text drafts, iOS MessageUI through a Flutter channel, phone dialler |
| Data persistence | SQLite profile, contact selection and active journey survive restart |
| Location and maps | Permission checks, GPS accuracy, timestamp and a Google Maps deep link |
| Asynchronous services | HTTP requests, scheduled local reminders, periodic GPS updates and browser polling |
| Packaging | Android Gradle and iOS Runner projects, versioned dependencies and a manual CI workflow |

## Components and responsibilities

The Flutter interface owns the active screen and form state. The service layer handles the SQLite store, validation, notification scheduling, location acquisition and HTTP JSON calls. The local Python relay uses SQLite transactions. The Supabase Edge Function verifies the session and confirmed email with Auth. It invokes a restricted PostgreSQL function for account, pairing and journey checks. Client roles cannot read private tables or invoke this function directly. Private Supabase Realtime channels signal inbox and contact changes. The visible app checks the inbox about every 24 seconds as a fallback. Optional Firebase Cloud Messaging can send a generic notification after the inbox write. A browser viewer reads journey state without receiving the credential for edits.

| Request | Inputs | Result |
| --- | --- | --- |
| POST /start | destination and minutes from 1 to 360 | Random viewer token, independent writer credential and UTC due time |
| POST /update | Both credentials, latitude and longitude | Replaces the previous fix and records receipt time |
| POST /watch | Viewer token | Destination, status, latest position, due and receipt time |
| POST /finish | Both credentials, arrived or stopped | Clears coordinates and closes the journey |
| POST /report | Public area and allowed category | Adds an unverified report |
| POST /feed | Empty JSON object | Up to 50 latest reports within 24 hours |

All timestamps are Unix seconds. The client requests a fresh fix about every 12 seconds while visible. With per-trip consent, a foreground location service on Android or Core Location background mode on iOS also streams fixes as the OS permits. The cloud viewer requests a browser refresh every 15 seconds while active. Check the UTC fix time and refresh manually if needed. The local viewer polls every 10 seconds and flags updates older than a minute. GPS, network delays and OS scheduling affect freshness. The viewer's timestamp records server receipt. The link expires 30 minutes after the deadline, or 15 minutes after closure. The local relay purges expired records on subsequent requests. A scheduled database job deletes expired records every 15 minutes. Only the latest fix is stored for an active trip. See [Supabase setup](SUPABASE.md).

## Guardian 3 alerts and invitations

A five-second cancellable countdown separates a tap from an alert. If the app becomes inactive during this window it cancels. On completion, cloud requests and text drafts are separate. The function stores messages in the inbox before calling the push transport. Push acceptance cannot prove that a person saw an alert.

Invitations expire after one day. A PostgreSQL transaction checks the intended verified email and consumes the code. Pairing is directional and starts with selection off. Recipients can leave. The backend rechecks selection at dispatch, limits SOS frequency, and filters inbox entries after one hour. Registration identifiers prevent an older phone from refreshing over a newer one.

The onboarding guide explains consent and limitations. Theme preference, local profile, local contacts, active trip and history are kept in SQLite. The interactive map supports pan, zoom, recentering and opening a position received in an SOS. It uses OpenStreetMap tiles.

## Privacy and constraints

- Contact numbers stay in local SQLite. Local data is device-wide. Signing out of a cloud profile does not clear it. Local and relay databases are not encrypted by the application. Use fictitious demo data and clear app storage and the relay database after testing.
- A link grants read access to whoever holds it. The Supabase viewer receives the token in a query parameter that can appear in browser history and server logs. The local viewer sends a URL fragment in a POST body. Sharing the link, clipboard content or screenshots can disclose location. Opening Maps sends coordinates to Google.
- Closing offline stops new uploads but the relay may keep the last position visible until expiry. Notify contacts directly. A missed check-in changes the viewer status and does not prove an emergency.
- Run the classroom server only on an isolated network. Plain HTTP can expose data. Release clients require HTTPS. Public deployment needs a production server, access controls, moderation, abuse limits, secure storage and operational monitoring. Reports are not vetted safety advice.

## Validation checklist

| Scenario | Expected observation |
| --- | --- |
| Empty circle, tap SOS | Contact setup appears |
| Save duplicate or invalid number | Input is rejected |
| Deny location | A text draft remains available without a map |
| Start local journey, reopen after due time | Overdue status remains visible |
| Open link on second device | Last update and destination match the traveller |
| Background for over a minute with background GPS disabled | Local viewer warns of a stale fix. Refresh the cloud viewer and compare its UTC timestamp. |
| Stop journey online | Coordinates disappear and future updates fail |
| Submit a report on one phone | Second phone sees it after refresh |
| Disable relay | Clear failure state, local SOS still usable |

The verification suite includes ten Flutter and Dart checks, three Python relay tests and five PostgreSQL scenarios under one parent test. The cloud smoke test used two disposable accounts to verify pairing, inbox delivery and removal of shared coordinates on arrival. Remote push delivery remains unverified. See the [successful build](https://github.com/AghaZorainKhan/Guardian-Project-/actions/runs/51263272755). No live device results are implied. Run the automated tests described in the README. Check real device permission prompts, text delivery, lifecycle transitions, notification timing and iOS signing separately before presenting.

## Viva prompts

**Why two credentials?** A recipient can check progress without being able to forge arrival or overwrite coordinates.

**Why use a browser viewer?** A trusted contact can monitor the journey without installing Guardian. This also makes link privacy important.

**Why store a deadline instead of decrementing a counter?** The deadline allows the app to recover after suspension or restart. It depends on correct device and server clocks.

**Why avoid automatic SMS?** The system composer gives the traveller a chance to check the recipient, contents and charges. The trade-off is a manual Send action per recipient.
