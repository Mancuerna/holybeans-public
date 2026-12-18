# HolyBeans on Google Play

The [Spanish description](es-ES/description.txt) and [English description](en-GB/description.txt)
accompany each locale’s title and short description in [Spanish](es-ES/listing.json)
and [English](en-GB/listing.json). Each row below shows the phone screenshots in upload order.

[![Spanish feature graphic](es-ES/feature.png)](es-ES/feature.png)

| History | Inventory | Extraction | Freshness | Statistics |
| --- | --- | --- | --- | --- |
| ![Historial](es-ES/1.png) | ![Granos](es-ES/2.png) | ![Extracción](es-ES/3.png) | ![Frescura](es-ES/4.png) | ![Datos](es-ES/5.png) |

[![English feature graphic](en-GB/feature.png)](en-GB/feature.png)

| History | Inventory | Extraction | Freshness | Statistics |
| --- | --- | --- | --- | --- |
| ![Brews](en-GB/1.png) | ![Beans](en-GB/2.png) | ![Extraction](en-GB/3.png) | ![Freshness](en-GB/4.png) | ![Stats](en-GB/5.png) |

## Refresh the artwork

After the [Flutter setup](../README.md#build-from-source), run these commands from the repository root.

```sh
flutter test --no-pub tool/store/render_test.dart
python3 -m tool.play_listing
python3 -m unittest tool.tests.test_play_listing
```

The renderer uses the app’s widgets, fonts and a temporary in-memory journal.
Dates follow the day of generation. It overwrites the numbered PNGs and
`feature.png` in both locales. Review the images at full size and commit the
ones you intend to use. Optional thumbnails go in ignored `artifacts/`.
The offline check expects four to eight consecutive 1080 × 1920 phone screenshots
starting at `1.png` and one 1024 × 500 feature graphic, all RGB PNGs.

## Update the listing

Use **Update Google Play listing** from `main` in GitHub Actions. Check that the
selected commit contains the intended artwork and that the features shown are
available to Play users.

| Mode | Effect |
| --- | --- |
| `check` (default) | Check both locales offline without Play credentials. |
| `validate` | Upload to a temporary Play edit, validate it and discard it. |
| `submit` | Validate and submit both locales together for Google review. |

**Before either online mode**, check that no one is editing the app in Play Console
or using the same account for another API edit. Opening a new edit invalidates
the account’s previous edit for this app. Committing may send other pending
changes for review. Check Publishing overview first. The workflow shares the
release publisher’s concurrency group and uses the protected `play-production`
environment, `RELEASE_AUTOMATION_ENABLED` and `PLAY_SERVICE_ACCOUNT_JSON`.
The account needs **Manage store presence** for HolyBeans.

Both locales must already exist. Submission changes the title, both descriptions,
phone screenshots and feature graphic. The video, icon, tablet screenshots,
other locales, app bundles and release tracks are preserved. A review in
progress blocks submission. If a commit is unconfirmed or cleanup fails, check
Play Console before retrying. Google controls review and publication timing.
