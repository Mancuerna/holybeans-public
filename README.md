<p align="center">
  <img src="android/app/src/main/res/drawable-nodpi/ic_launcher_art.png" width="112" alt="HolyBeans icon">
</p>
<h1 align="center">HolyBeans</h1>
<p align="center">Your coffee, from the first bean to the last sip.</p>
<p align="center">
  <a href="https://play.google.com/store/apps/details?id=com.caffeinateddev.holybeans">Get it on Google Play</a> ·
  <a href="https://holybeans.jacortes.me/docs/">User guide</a> ·
  <a href="https://holybeans.jacortes.me/home/">Website</a> ·
  <a href="README.es.md">Español</a>
</p>
<p align="center">
  <a href="https://github.com/Mancuerna/holybeans-public/actions/workflows/ci.yml"><img src="https://github.com/Mancuerna/holybeans-public/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <img src="https://img.shields.io/badge/platform-Android-3DDC84" alt="Platform: Android">
  <img src="https://img.shields.io/badge/built_with-Flutter-02569B" alt="Built with Flutter">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--only-blue" alt="License: GPL-3.0-only"></a>
</p>

HolyBeans is a coffee journal for people who enjoy making, tasting and learning
about coffee. Keep your beans, recipes, equipment and tasting notes together,
then return to the cups you loved and make them again.

Your journal lives on your device. Everyday use needs no account. Google Drive
backups and device connections are optional.

## Make every cup your own

- **Extraction profiles:** create cup-flow curves, pressure curves or both from Equipment or a saved shot. Edit control points, keep favorites and follow them in the assistant on one clock. Combined profiles open on one chart with separate flow and pressure axes, live readouts and an optional separate-chart view. Turn your phone sideways or tap the expand button to follow the guide in landscape. After stopping the timer, tap “Back to shot” to review and save the brew. Share profiles as JSON. Backups include the library and the reference used for each shot.
- **Know your beans.** Track roasters, origins, roast dates, remaining coffee,
  frozen portions and the coffees you have finished.
  Tap **Available** on Home to estimate how long your coffee will last.
  Choose 7 or 30 complete days, optionally include frozen coffee and drag
  along the chart to see the projected weight for a date. The daily average
  includes days without brews since your first entry.
- **Find your recipe.** Record espresso and filter brews with dose, yield, grind,
  temperature, time, ratings and notes. Repeat a favourite or compare experiments.
  Filter history by method or recorded accessories independently, or combine
  them to find brews that used every selected accessory.
  Save portafilter weights with their baskets and subtract the tare to fill your
  espresso dose, manually or from a connected scale.
- **Follow the brew.** Use timers, pour plans and optional connected scales or
  pressure measurements. Explore recorded curves and extraction measurements.
  For espresso and filter coffee, expand the scale chart to see time, weight
  and flow in landscape. In Settings → Brewing and journal → Full-screen chart,
  choose to expand it manually, on rotation or when extraction starts. With
  Android auto-rotate enabled, rotation mode returns to the form when you
  turn the phone upright. A filter water plan highlights the next bloom or pour
  and shows how much water to add. After three seconds of stable weight at
  the water target, the display estimates drawdown time from the start of
  that pause. Return to the form at any time without interrupting the recording.
- **Taste and explore.** Keep personal cupping notes, record café visits and see
  how your habits change through statistics.
- **Keep your setup together.** Manage grinders, brewers, other tools and water
  recipes. Share coffee and brew cards, or print labels with supported printers.
  In Equipment → Methods → ⋮ → Maintenance, set reminders by brew count or
  days for each espresso method and log completed tasks.
- **Bring your journal along.** Import BeanConqueror exports or a Beanstats backup JSON
  from Settings → Import and export. Export or restore HolyBeans backups with photos.

English and Spanish are included, with light and dark themes. See the
[user guide](https://holybeans.jacortes.me/docs/) for walkthroughs and limitations.

## Get HolyBeans

Install the Android app from [Google Play](https://play.google.com/store/apps/details?id=com.caffeinateddev.holybeans).
The store handles app signing and updates. Release bundles (`.aab`) are publishing
artifacts, not files you can install directly on a phone.

HolyBeans requires Android 8.0 (API 26) or later. iOS is not supported, and this
repository does not include an iOS project.
Bluetooth and printer support varies by model and firmware; some integrations
are experimental. See [device support](docs/DEVICES.md) before choosing hardware.

Android allows HTTP connections for Meticulous and Gaggimate machines on the
local network. Optional Loffee Labs coffee search uses HTTPS and your API key;
see [integration data and credentials](docs/DEVICES.md#loffee-labs-coffee-catalog).

If Meticulous asks for authorization, select **Request access** and approve
HolyBeans on the machine. See [pairing and older firmware](docs/DEVICES.md#meticulous-pairing).

In the **Add bean** menu, choose **Import from link** and paste an English or Spanish roaster product page. Choose a bag size when available and review the details before saving. The app fetches the page over HTTPS and processes it on the device.

## Your data

The local journal works offline. You can export a backup including photos, and
optionally store independent backups in your own Google Drive. Drive backups
are **not automatic merging or live synchronization between devices**.

Migrations from schema 19 preserve existing journals, and backups from version 5
remain supported. See [data and compatibility](docs/DATA.md) and the
[privacy policy](https://holybeans.jacortes.me/).

## Build from source

Use Flutter **3.47.5** (Dart **3.13.4**), JDK **21**, and an Android SDK configured
for Flutter. After cloning this repository:

```sh
git clone https://github.com/Mancuerna/holybeans-public.git
cd holybeans-public
flutter doctor
flutter pub get
python3 -m tool.generate_release_notes
flutter gen-l10n
flutter run
```

For a locally installable development APK:

```sh
flutter build apk --debug
```

Release builds require all four environment variables: `HOLYBEANS_KEYSTORE`,
`HOLYBEANS_KEYSTORE_PASSWORD`, `HOLYBEANS_KEY_ALIAS`, and `HOLYBEANS_KEY_PASSWORD`.
Missing or blank values fail the build. For a local release-mode test with the
Android debug key, explicitly opt in:

```sh
ORG_GRADLE_PROJECT_allowDebugSigning=true flutter build apk --release
```

When invoking Gradle directly, use `-PallowDebugSigning=true` instead. This opt-in
is for local tests only; publishing requires the upload key. Complete signing
credentials take precedence over the opt-in.

A locally signed build cannot replace the Play installation unless its signing
identity matches. Keep a backup before changing how you install the app.

## Development

```sh
flutter analyze --no-pub
flutter test --no-pub test/schema_verifier_test.dart
# Full automated Flutter suite (benchmark is separate):
flutter test --no-pub
# Publishing and CI helper tests; no credentials or network required:
python3 -m unittest discover -s tool/tests
```

Generated database code is included. After changing Drift declarations and
schema snapshots, regenerate the code and update the migration tests:

```sh
dart run build_runner build --delete-conflicting-outputs
dart run drift_dev schema steps drift_schemas lib/data/database/schema_steps.g.dart
dart run drift_dev schema generate drift_schemas test/generated_migrations
```

CI repeats this generation and rejects differences from the committed files.
Localization sources are in `lib/l10n/`.

Read [CONTRIBUTING.md](CONTRIBUTING.md) for architecture, tests, Android integration
checks and device restrictions. Tests requiring an external real backup are
explicitly skipped when it is absent; CI never uploads personal journals.
See the [performance audit](docs/PERFORMANCE.md) for device measurements,
implemented optimizations and reproducible stress scenarios.

## Releases

Code changes run CI. Release Please collects changes in a release pull request.
Merging that PR creates a GitHub release; its bundle is built after validation.
**Publishing to Google Play is a separate manual action** using that same bundle.
See [release automation](docs/RELEASING.md) for setup and the exact checks.

## Contribute

Bug reports, translations and focused pull requests are welcome. Include steps
to reproduce a problem, the app version and the device model when relevant.
Please use fictional data in examples and remove personal details from logs.

## License and acknowledgements

HolyBeans is licensed under [GPL-3.0-only](LICENSE). Font and third-party notices
are included in [assets/licenses](assets/licenses/) and [assets/fonts/OFL.txt](assets/fonts/OFL.txt).

[BeanConqueror](https://github.com/graphefruit/Beanconqueror) and
[BeanStats](https://beanstats.com/) inspired parts of the workflow. HolyBeans is
an independent project with its own interface and text. See
[sources and credits](docs/SOURCES.md) for protocols, calculations and resources.
