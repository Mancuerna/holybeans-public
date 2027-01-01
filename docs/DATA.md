# Data and compatibility

HolyBeans stores its journal in SQLite through Drift. Photos are stored as files
and included in exported ZIP backups. The current database schema is **48** and
the current backup format is **46**. Historical database migrations from schema
19 and backup readers from version 5 must remain compatible.

`lib/data/database/` defines tables and migrations. `drift_schemas/` contains
schema snapshots, not personal journals. `test/schema_verifier_test.dart`
verifies historical migration paths. Repository transactions preserve the
relationships between coffees, brews, inventory and related records.

`lib/data/services/journal_backup/` and `journal_backup.dart` handle backup
collections, validation and restoration. Restoring a backup replaces the local
journal after confirmation. Before a local restore, HolyBeans verifies an
automatic copy of the current journal when automatic storage is available.
A failed check requires separate confirmation. Automatic copies include
cafe visits, cuppings and catalogs even without home brews. They reuse photos
that remain on the device. Full ZIP exports fail if a referenced file disappears
during capture. The BeanConqueror and Beanstats importers add records
to the journal. Both preview additions, detect repeat imports and preserve local edits.

For Beanstats, select a backup JSON with backup version 1.0. Embedded photos
are included. A coffee or home brew carrying the external ID of a previous
BeanConqueror import links to the existing journal entry. Recipe steps are
included in method notes. On subsequent imports, the preview compares the
coffee details, cover photo and original bag inventory separately. Changes
made only in Beanstats are applied automatically. If both apps changed the
same group, the preview keeps HolyBeans by default and lets you choose
Beanstats for that group. The balance is recalculated from the initial
weight, the doses in the backup and the remaining frozen portions. Repeating
a backup never deducts those doses twice. Later purchases and additional
photos stay intact. The saved coffee payload includes the last imported
consumption, local fingerprints and frozen portion IDs for the next comparison.

Archiving a Beanstats coffee retires its original bag and preserves the
calculated balance, including any frozen portions. Archived cards show the
archive date instead of stock. Restoring the coffee makes its balance available
again. Buying another bag keeps the retired bag separate. When keeping local
stock, a bag with local frozen portions or outstanding adjustments stays
accessible after repurchase. New and reassigned brews follow the coffee's
archive state in HolyBeans. History imported for a retired bag after a new
purchase can be restored individually. Reimporting the
backup repairs zeros saved by earlier versions when the original inventory
has not been edited locally.

Deleting a cafe visit clears its import mapping and
original payload so the same visit can be imported again. Migration and
restore also clean up mappings left by previously deleted visits.

The optional freezing reminder belongs to its lot. Existing lots start with reminders off. Backups preserve the choice and the phone rebuilds future notifications from the restored journal.

Schema 48 and backup 46 add optional bypass water to a brew. The beverage
weight and TDS describe the drink before dilution. The final weight and
estimated TDS are calculated from those measurements and the added water.
Extraction yield and recipe ratios still use the original measurements.
Older records have no bypass.

Schema 47 and backup 45 retain the ordered contributions of additional
frozen portions in a brew. The original portion and its grams stay in their
existing fields. The remainder after all frozen contributions comes from
unfrozen stock of the same bag. Reducing the dose keeps frozen contributions
in order and returns unused grams to their portions. Deleting a portion moves
only its contribution to the unfrozen share. Historical balances are unchanged.

Schema 46 and backup 44 add optional espresso maintenance reminders and
their dated completion records. Earlier journals start without reminders.
Each reminder uses the latest completion or its initial starting point.
Archived brews count. Day intervals use local calendar days. Changing the
method to another category hides its reminders until it is espresso again.
Meticulous piston history remains separate.

Schema 45 and backup 43 record the personal percentage consumed on each
home brew, robusta and decaf percentages on coffees, and an optional daily
caffeine limit. Older entries count as fully consumed. A repeat starts at
100% even if the original was shared. Inventory always uses the entire dose.
Archived entries remain in the history. Estimates use the current bean
composition and method, so corrections apply retrospectively. A missing
dose makes the total partial. Café visits and cuppings are excluded.
The daily total resets at local midnight. The projection carries over.
Bedtime defaults to 23:00 and is saved as local clock minutes on the device,
outside journal backups. The simulator previews one additional drink now
until you clear it or leave the page. It reads favourite recipes and the
30 most recent non-archived brews with a dose. The chosen share applies
to a full recipe, independent of how much you drank originally. Simulating
a drink does not write a brew, consume stock or affect the daily total.

The brew form previews the selected day's intake with the draft share
included once. It omits the original entry during edits. Reaching or exceeding
the optional limit shows a warning without preventing a save. The stored
preference and backup field remain unchanged.

Each physical bag is a coffee lot. Additional purchases have a separate price
in cents, including zero for a gift or null for unknown. A single historical
lot inherits its coffee's exact price. Multiple historical lots retain the
shared amount on the coffee and use their combined purchased weight for
estimates. Adding a bag excludes its weight from the historical price
calculation. Existing lot IDs, signed balances, frozen portions and adjustments
survive upgrades and restores. New purchases store a hash of the original
request, including the initial frozen weight and date. A retry must match
that request. Historical purchases have no hash, so their identifiers cannot
be reused to submit purchases.

Open cuppings protect their coffees and bags from deletion. When an older
draft refers to missing stock, the user can reassign cups and keep the scores.

Buying another bag of an archived coffee reactivates the coffee. Previously
archived brews retain their archive dates and can be restored individually.
Explicitly restoring a coffee still restores the brews archived along with it.
When several bags are active, the freshness detail lets the user choose a bag
and calculates its age using its own roast date and freezer history.

Bag-end blends have their own coffee and lot. Each source stock adjustment
records the destination lot and a snapshot of the source roast date. The
adjustment delta is the contribution in grams. Transferring stock and creating
the blend happen in one transaction. The optional source archive follows it.

To move your journal **and photos** to another phone, export a manual ZIP backup
on the original phone, transfer the ZIP, and restore it on the new phone.

Since version 1.20.0, a new Drive backup uploads the journal and its photo
references. On restore, HolyBeans reconnects photos that are still available
locally. On a new phone those references alone cannot recover the image files.
Drive backups are restored manually and replace the local journal.

Tests with external real backups are optional locally and explicitly skipped
when their environment variables are absent. Maintainers validate affected
migrations privately with real data before distribution. Never commit those
fixtures or upload their contents as CI artifacts.

See [sources](SOURCES.md) for calculation references and third-party resources.

Extraction profiles are stored in `extraction_profiles` with versioned JSON, favorites and last-use time. Schema 39 adds this table and an optional `brews.extraction_profile_json` snapshot. Backup 37 includes the library and snapshots; older backups restore an empty library. A profile can contain cup flow in g/s, pressure in bar, or both, on the extraction clock including preinfusion. Deleting or editing a library profile never changes an existing brew snapshot. The standalone `holybeans-extraction-profile` format is version 1; imports also accept the designer demo versions 2 and 3. Missing measurement segments are retained, and incomplete flow curves do not imply a calculated yield.
