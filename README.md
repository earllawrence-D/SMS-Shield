# ShieldSMS

ShieldSMS is an Android thesis prototype for detecting smishing (SMS phishing) and screening calls from unknown numbers. Flutter handles the interface and SMS classifier. Kotlin handles Android SMS access, contact lookup, and call screening.

## Run the app

- Use Flutter 3.35 or newer with Dart 3.9 or newer, as required by the checked-in lockfile.
- Install the Android SDK and JDK 17.
- Use an Android 10 (API 29) or newer device or emulator. For real SMS or call testing, use a device or emulator that can receive the relevant traffic.

```sh
flutter pub get
flutter test
flutter run
```

ShieldSMS requests access on first launch. You can revisit each request under **Menu > Settings > Android permissions**.

| Access | What it enables |
| --- | --- |
| SMS access | Read messages already in the Android inbox and receive new SMS |
| Contacts | Check whether a screened number is saved |
| Call screening | Let Android send eligible calls to ShieldSMS for screening |

## Using ShieldSMS

- **Messages** opens by default. With SMS access, the app imports the Android SMS inbox. Pull down to refresh, use the search field to find a message, or tap a message to see its risk class and Link, Request, and Pressure results. Skipped subsystems appear as **Not evaluated**.
- **Blocked** holds messages automatically moved out of the ShieldSMS inbox. The default minimum risk class for automatic blocking is **Highly Suspicious**. Long-press any message in **Messages** and confirm **Block message** to move it manually. Use **Undo block** to restore a message to the ShieldSMS inbox.
- **Unknown calls** shows recent screening decisions and their reasons. With the call-screening role and Contacts access, the default behavior rejects unsaved callers. Saved contacts are allowed. If Contacts access is unavailable, screened calls are allowed. The next call from the same unsaved number is allowed after three rejections within a 20-minute window. Call screening uses its own rules.
- **Settings** provides light and dark appearance, Android access requests, and a version history with version numbers and an update count.

SMS quarantine applies only inside ShieldSMS. Android's system inbox and default messaging app keep their copies. Incoming SMS are queued by the Android receiver. ShieldSMS analyzes them when the Flutter app processes the queue, including on launch, resume, manual refresh, or a live arrival notification. The app keeps its message records, call-screening history, and settings in local preferences.

## How SMS detection works

The classifier scores the SMS body. The sender is stored separately. Seven characteristics feed three fuzzy subsystems.

| Subsystem | Characteristics | Rules |
| --- | --- | ---: |
| Link | C1 Shortened URL, C2 Suspicious URL structure | 9 |
| Request | C3 Sensitive-information request, C4 Call to action, C5 Organization impersonation | 27 |
| Pressure | C6 Urgency or time limit, C7 Threat or reward lure | 9 |

Each subsystem uses zero-order Takagi–Sugeno–Kang (TSK) inference with Low, Medium, and High memberships. A final 27-rule system combines the subsystem outputs. The hierarchy uses 72 rules, compared with 2,187 rules in a flat seven-input system with three memberships per input.

The classifier uses lazy feature extraction in its early-exit pass. After evaluating a subsystem, it can skip the remaining subsystems when the minimum and maximum possible final scores fall in the same risk class. This preserves the classification. On early exit, the pass reports the midpoint of the bounds as its score. The engine also runs a separate full evaluation for comparison, so the current implementation still computes all features for the reference score.

The current thresholds in [lib/engine.dart](lib/engine.dart) are 0.16 and 0.27. Scores below 0.16 are **Normal**, scores from 0.16 up to 0.27 are **Suspicious**, and scores of 0.27 or higher are **Highly Suspicious**. The thresholds were tuned using provisional labels. Treat them as prototype values.

## Verification

- Run `flutter test` to check rule counts, monotonicity, score bounds, early-exit classification agreement, and regression examples.
- For the SMS flow, grant **SMS access**, receive a test SMS, and open **Messages** or **Blocked**. Tap the message to inspect the result. Try blocking a message manually and restoring it.
- For the call flow, grant **Contacts** and **Call screening**, then place four calls from the same unsaved test number within 20 minutes. Check **Unknown calls** for three rejected calls followed by an allowed call.

## Project structure

| Path | Responsibility |
| --- | --- |
| [lib/main.dart](lib/main.dart) | Active Flutter screens, navigation, and message analysis |
| [lib/state.dart](lib/state.dart) | Message processing, persistence, permissions, and the native bridge |
| [lib/engine.dart](lib/engine.dart) | Feature scoring, fuzzy inference, and verification |
| [lib/screens.dart](lib/screens.dart) | Earlier demo screens with simulators and filter controls, outside the current navigation |
| [android/app/src/main](android/app/src/main) | Android manifest, inbox access, SMS receiver, and call-screening service |
| [test/engine_test.dart](test/engine_test.dart) | Classifier tests |

Flutter and Kotlin communicate through the `shieldsms/native` platform channel. The SMS and call flows follow the system architecture described in Chapter 3 of the thesis.
