# Reader imports and reversible cleanup

## Reading a song

The full-song chord list begins collapsed beneath **Chord changes (N)**. Opening
it reveals the existing fingering buttons; closing it returns that space to the
chart. It uses the same checked, transposed chord names and cached reader view.
The disclosure state is temporary, closes when another song opens or the app is
recreated, and causes no library write or additional chart calculation.

## Removing embedded advertisements

**Automatic cleanup** starts on and is available in the import form and Settings.
It applies when saving a new song. Existing saved songs, reopening a restored
original, and explicitly editing a saved song do not silently trigger cleanup.
**Clean up** also works with automatic cleanup off.

The recognizer removes only a complete embedded video-advertising wrapper with
its header, playlist structure, and closing controls. Chordless passages,
isolated advertising words, URLs, incomplete wrappers, and unrecognized material
stay in the chart. There is no trained classifier or external service call.

When cleanup first changes a song, the complete original is saved separately.
**Revert original** restores that text, including whitespace, Unicode and line
endings. Repeated cleanup and later edits preserve this first original. Revert
restores the source; it leaves transpose and capo display settings alone. Sharing
and exporting use the current source, without applying display transposition.

The checked `CleanupPlan source` carries equality evidence that retained and
removed fragments reassemble to that source. This proves reconstruction of the
input; it does not prove that a structurally recognized passage was semantically
an advertisement. Retaining the exact original addresses that classification
uncertainty.

## Import paths

- Paste chart text into Import / Search or share plain text from another app.
- Choose one text chart or legacy `.pl` setlist in the Android document picker.
- Share one attachment through Android `EXTRA_STREAM`; the attachment takes
  precedence over an accompanying caption, and its filename selects `.pl` import.
- Paste or share an HTTPS chart URL. The downloaded chart enters the editable
  review form. A URL cannot be saved as though it were already the chart.

The extractor accepts preformatted HTML fragments, keeps `<br>` line breaks,
and reads supported embedded chart content. Unsupported pages produce a visible
failure. An older download cannot overwrite a newer request, a cancelled import,
or text edited while the download was running. Native completion snapshots the
live editor before Lua checks the request ticket and original URL draft.

Search web still uses the existing IB/ICU handoff. These import changes do not
establish complete third-party search-result navigation. ZIP, multiple-file and
whole-library import are separate capabilities and are not added here.

## Persistence and acceptance

The existing length-framed protocol gains `A` for the automatic-cleanup setting
and `O` for each original chart. Older libraries default to automatic cleanup on
for future imports without altering their existing charts. Duplicate or orphaned
original records are refused. Original backups are omitted from the selected
chart's managed rendering request; they remain in the durable library.

The maintained checks cover the source-indexed proof's wrong-source rejection,
conservative recognition, exact restoration, repeated cleanup, edits, storage
recreation, failed-write retry, old libraries, and the actual Lua-to-Idriç request
path. Import tests cover stale responses and drafts. The Android acceptance driver
uses the installed app's controls and shared file intents, including process death,
cleanup off, manual cleanup, restoration, previous songs and repeated setlist
entries. Those checks must pass on the candidate's own source revision before
merge; host execution and Android execution remain distinct results.

The private songbook corpus is supplied as an optional host-test input. Its lyrics
are not committed to this repository. The current PR and workflow retain the exact
source, signed candidate artifacts and API29/API34 acceptance receipts. A successful
emulator run does not establish physical-device performance or publish a website.
