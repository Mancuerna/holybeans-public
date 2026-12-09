# Gemini Nano import prototype

The main Android app offers optional Nano suggestions on eligible devices. To install a separate copy for testing, build the interactive prototype with the following command. The prototype uses an independent package ID ending in `.nano` and requires Android API 26 or higher. ML Kit checks device eligibility at runtime. In the link import dialog select the Gemini Nano option to enable inference or download the model. Review the quoted evidence before accepting each suggestion.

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

## Three-format Pixel benchmark

HolyBeans Nano Lab installs as `com.caffeinateddev.holybeans.nano.lab`. It includes the prepared inputs and reference values locally and can run without USB. Start the comparison in the foreground. Pause between calls or resume after closing the app. **Guardar informe ZIP** opens Android's file picker and also works on a partial run.

Build from the frozen audit files:

```sh
audit=artifacts/importacion-tostadores-2026-12-08
mkdir -p build/nano-lab-assets/flutter_assets
python3 benchmark/nano/prepare_references.py "$audit/variantes-102-after.csv" build/nano-refs.json
dart run benchmark/nano/prepare.dart "$audit/nano-corpus.tar.gz" build/nano-refs.json build/nano-lab-assets/flutter_assets/nano-format-corpus.bin
ORG_GRADLE_PROJECT_nanoBenchmark=true flutter build apk --profile --target-platform android-arm64 -t benchmark/nano/lab.dart
```

All three variants use the same baseline bean, missing fields, extraction instructions, temperature and output allowance (512 tokens). Format order rotates across pages. The two expanded variants share a prefix of sanitized product-page blocks sized using the device's token counter. Simplified HTML retains headings, lists, table cells and pictogram labels. Quotes are checked against the visible text of the retained source. All references stay outside the prompt.

The ZIP contains:

- `results.jsonl` with the exact submitted prompt and validation text for each inference, device/model, token counts, baseline, original candidate texts, finish reason, accepted fields, rejected submissions and reasons, reference comparisons and durations in microseconds. The inference duration measures the model channel call, separately from token counting and validation. Empty sources, parser failures and unavailable facts keep their slots.
- `attempts.jsonl` with interrupted or retryable SDK failures reported by the model, including available retry hints. Reopening the app resumes from the first unfinished combination.
- `comparativa.csv` and `summary.json` with counts, median and p95 of successful generation calls (including malformed answers), exact reference agreement and coverage of reference-backed gaps. The summary records hashes of the frozen captures and packaged inputs.
- `revision.csv` for field-by-field review. Differing values can be valid translations or synonyms. Fields lacking an independent reference require manual review. The Spanish references are the audit's process, variety and tasting-note columns. International references are selected facts checked against the frozen pages. The comparison measures enrichment of missing fields; identity and bag prices are determined by the baseline importer.
