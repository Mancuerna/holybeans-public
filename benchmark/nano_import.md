# Gemini Nano import prototype

Build the interactive Android prototype with the following command. The prototype uses an independent package ID ending in `.nano` and requires Android API 26 or higher. ML Kit checks device eligibility at runtime. In the link import dialog select the Gemini Nano option to enable inference or download the model. Review the quoted evidence before accepting each suggestion.

```sh
ORG_GRADLE_PROJECT_nanoPrototype=true flutter build apk --debug
```

## Replay a frozen corpus

Use the same captured HTML and locale on each run. Prepare a tar archive containing UTF-8 HTML files and a top-level `manifest.json` array. Each entry has a `url`, an optional `resolvedUrl` after redirects and a relative `file` name. Omit `file` for a failed capture so the denominator stays fixed. Prepare the model in the interactive prototype before timing an available device.

```sh
ORG_GRADLE_PROJECT_nanoPrototype=true flutter build apk --debug -t benchmark/nano_import.dart
adb install -r build/app/outputs/flutter-apk/app-debug.apk
pkg=com.caffeinateddev.holybeans.nano
adb shell run-as "$pkg" mkdir -p files/nano
adb exec-in run-as "$pkg" tar -xf - -C files/nano < corpus.tar
adb shell am start -n "$pkg/com.caffeinateddev.holybeans.MainActivity"
adb exec-out run-as "$pkg" cat files/nano/results.jsonl > results.jsonl
```

Keep the app in the foreground until its screen displays the final count before copying the results. Each row records baseline data, bag variants and model availability. Eligible rows on an available device also record the generation call duration in microseconds (including first-use startup), accepted literal evidence and the candidate enriched record. Compare both records with independent product references to score accuracy. Count failed and skipped pages separately. Parser and inference timings exclude the original web request and model download. Debug build timings should only be compared with the same build mode.
