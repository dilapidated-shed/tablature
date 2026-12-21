# Reader imports and reversible cleanup

## Reading a song

The first row returns to **Songs** or transposes by one semitone. The next
row starts or pauses scrolling and sets the speed. The third row opens one
panel at a time. Tap the selected panel again to close it.

| Panel | Actions |
| --- | --- |
| Changes (N) | Show the distinct chords in their current spelling and tap one for fingerings. |
| Key & capo | Change the capo, transpose between declared keys or choose a spelling. Original spellings appears when a spelling preference is active. |
| Song menu | Edit, share or save a file. Clean up a chart or restore its original. Go to Setlists or Settings. Delete song opens a separate confirmation. |

The panel scrolls independently of the chart, so opening it partway through a
song shows its first row. The panel choice is temporary. Opening or closing it
reuses the checked chart and saves no menu state. A changed chart position is
still saved. Returning from a fingering or reopening the app closes the panel.
If the panel fills a short window, the scroll timer waits for a visible chart.
Earlier versions included utility rows in the saved pixel offset. A previously
scrolled song can reopen a few lines further down on the first upgrade. The old
row heights depend on the screen and font, so the app keeps the saved offset
instead of estimating a conversion.

Songs and setlists use a full row for each title. **Resume song** returns to
the selected chart with its key, capo and reading position. Choosing a song by
title opens it from the beginning. Editors keep **Save** and **Cancel** above
the fields. Cancel returns to the screen that opened the form.

## Removing embedded advertisements

**Automatic cleanup** starts on and is available in the import form and Settings.
It applies when saving a new song. Existing saved songs, reopening a restored
original, and explicitly editing a saved song do not silently trigger cleanup.
**Song menu** includes **Clean up** even with automatic cleanup off. It offers
**Revert original** only when the saved backup differs from the working text.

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
- Use **Choose files** for text charts or legacy `.pl` setlists. Long-press
  the first file in Android Files to begin a multiple selection. A single file
  enters the editor. With several, check the list of songs and skipped files
  before confirming. One selection may contain up to 256 files and 16 MiB.
- Enter search terms in the title field and tap **Browse in IB**. Open a
  result and tap **Use chart**. IB can return a selection, preformatted chart
  blocks or visible page text. Check spacing and remove surrounding page text
  before saving. The editor refuses to replace an existing nonempty draft.
- Share one attachment through Android `EXTRA_STREAM`; the attachment takes
  precedence over an accompanying caption, and its filename selects `.pl` import.
- Paste or share an HTTPS chart URL. The downloaded chart enters the editable
  review form. A URL cannot be saved as though it were already the chart.

The extractor accepts preformatted HTML fragments, keeps `<br>` line breaks,
and reads supported embedded chart content. Unsupported pages produce a visible
failure. An older download cannot overwrite a newer request, a cancelled import,
or text edited while the download was running. Native completion snapshots the
live editor before Lua checks the request ticket and original URL draft.

**IB text search** still uses the existing IB handoff. The interactive option
requires the matching IB update. A provider can demand verification or deny
access. Neither option automatically saves text from the web.

The batch preview distinguishes a repeated song from another song with the
same title. Distinct charts get numbered names. Setlists resolve after charts,
so an earlier setlist can reference a later file. Ambiguous or missing entries
skip that setlist. Checked imports accumulate in a private candidate and
publish in one file replacement. Cancel before publication keeps the old file.
ZIP and whole-library restore are separate operations.

Songs are displayed in pages of 24. Menu changes reuse the chart and native
reader views. Android reads selected documents and stages saved bytes on
workers. Chart preparation, edit checks, batch checks and large-library
admission use checked requests on a background thread. Lua retains ownership
of the current draft and applies only the latest pending render. A navigation
write uses a private temporary file. If new taps arrive before publication,
the latest session supersedes that write. Encoding, the final rename, a
lifecycle flush and some other changes still run on the event thread.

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
