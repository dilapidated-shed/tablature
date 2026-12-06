# Reversible song-chart cleanup

## Intended result and types

Remove a complete, recognisable embedded video-advertising widget from imported
chart text. Retain every original decoded character so **Revert original** can
restore it after persistence, repeated cleanup, transposition, or editing.
Automatically attempt cleanup for a new import unless the user disables it;
existing charts change only after their explicit cleanup action.

- A chart source is `Text`; transport remains the existing validated UTF-8
  boundary. Line endings and whitespace are source, not formatting suggestions.
- `cleanup_part` records retained source or a removed complete video widget.
  Both retain the exact input fragment.
- `CleanupPlan source` contains ordered fragments and equality evidence that
  reassembling **all** fragments is the original source. Rendering keeps only
  retained fragments. The proof checks preservation, not the meaning of lyrics.
- `plan_cleanup : (source : Text) → Maybe (CleanupPlan source)` refuses a plan
  whose source reconstruction differs. Refusal leaves the source unchanged.
- `clean_chart : Text → Text` is pure. Reader events and the existing durable
  writer own effects; cleanup never fetches or publishes anything.
- Reader persistence adds an `A` preference record and per-song `O` original
  record, preserving the existing `S` active text and all legacy records.

## Recognition and recovery boundaries

The supplied charts contain a closed video widget: a `Powered By`/`NextStay`
header, playlist labels ending in `NOW`, subsequent `PLAYING` labels, and a
closing `PLAYING` line containing both arrow-icon labels and
`Created with Sketch.`. Only a complete structurally matching widget is removed.
An incomplete block, an ordinary lyric/chord line inside a candidate, an isolated
keyword, a section heading, a URL, or a chordless passage is retained. Lookahead
is bounded to 64 lines; unrecognised larger blocks remain intact.

The first snapshot is stored only when cleanup actually changes a song. Repeated
cleanup and subsequent edits retain it. Revert copies it back into active source
and retains the snapshot. Deletion removes both active and original records.
Importing into a new song identifier may clean automatically; saving an existing
identifier is an explicit edit and never triggers automatic cleanup again.

This is a deterministic recognizer, not a trained SVM. The supplied corpus is
private acceptance material. Committed tests use invented chart/headline text.

## Current recovery and acceptance target

The earlier local candidate and build directory were lost before publication.
This reconstruction starts at current integration base
`477a453debfb3d19ddb06854e23d6f47fa98ded6`. It retains that base's combined
`reader_view`/managed `j` path and startup checks. The existing `CheckedRequest`
host entrypoint is reused, rather than creating a parallel implementation.

Previously observed host results are historical only. Recovered cleanup source
will be compared with its recorded SHA-256
`f930d2e5180efe08093ae5bb6e59ea9d0cbfc7e865650ec9e9fc6a52f7fdd663`; a match establishes
source recovery, not acceptance of this new combined application revision.

Required compiler source:
`e7e03fdc896d3740c735c603b5fed792e6172d83`.
The older available bootstrap compiler does not accept the application's
existing Unicode minus syntax. It may bootstrap the pinned compiler; source
syntax and the maintained backend must not be replaced to hide that boundary.

At the initial reconstruction checkpoint, core checking, host execution, managed
DEX/ART, signed packaging and installed API29/API34 acceptance were pending.
Fresh local results are recorded below. The maintained workflow must still
execute the combined candidate's own checks, packaging and installed receipts
before integration. Physical C67 evidence remains separate.

## Language work

The task exercises source-indexed equality evidence around a text transformation,
then lowering its erased proof and runtime fragments through the maintained
managed DEX path. The wrong-source negative control must reject a
`CleanupPlan "changed"` presented as `CleanupPlan "original"` for the explicit
index mismatch, not for a missing import or unrelated compiler error.

Record any new compiler/backend failure and the smallest reproduction here.
Do not replace the checked cleanup owner with another-language implementation.

## Fresh recovered-source host receipt

Tested source: `8fa38b2a5bb9a3a7a6b94e5f0b2d657b23a626fb`, based on
`477a453debfb3d19ddb06854e23d6f47fa98ded6`. The compiler source is exactly
`e7e03fdc896d3740c735c603b5fed792e6172d83`; its rebuilt Chez artifact reports
`0.8.0-e7e03fdc8` and has SHA-256
`6dd35123385cae625051067f342d38055e71a73b6b2558bc76124a4c84a7d4d7`.
The pinned compiler was rebuilt with its normal optimize-3 Chez
stage, without application syntax changes or compiler-source substitutions.

Fresh build directories were used, so the older bootstrap compiler's application
cache could not supply this result. Local `contrib` was supplied through
`IDRIS2_PATH` because the bootstrap prefix lacks installed package metadata;
the maintained workflow continues using its declared `-p contrib` environment.

1. `Main.idric`, `-Werror --check`, `--build-dir build/pinned-core`: all 12
   application/test modules checked; exit 0.
2. The same `Main.idric`, `-Werror`, compiled to
   `build/pinned-exec/chordreader-tests`; compile exit 0. After copying the
   compiler's support library beside the executable, execution exited 0 with
   **`PASS 6953 checks`**. This includes the existing 6907 checks, all 21 cleanup
   checks, and all 25 reader/managed-transition cleanup checks. The current
   startup combined-view differential tests were included.
3. `CleanupControls/RejectLostOriginal.idric`, `-Werror --check`, fresh
   `--build-dir build/pinned-negative`: exit 1 for the intended source-index
   mismatch, **`Mismatch between: "changed" and "original".`** The failure was
   not a missing import, invalid syntax or environment error.

The host test artifact `chordreader-tests.so` has SHA-256
`c87a6d2b95afe9e815211cc1d3e50f177733592bf7c2b43ef627fd47b43ed046`.
The recovered `Cleanup.idric` exactly matches the recorded hash above;
`CleanupReaderTests.idric`, including the effective second-cleanup-after-edit
case, has SHA-256
`512fbe611f1b6444ecc9dc84527755c71784f3987b4a7373725e3d83a33b0b8f`.

These are current local source/host receipts. They do not establish managed
DEX/ART execution, native compilation, signed packaging, installed Android
acceptance, physical-device behavior, or acceptance of later source revisions.
