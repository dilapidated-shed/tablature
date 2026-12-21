# Why opening the song list verifies the notes of a scale

## Question and type sketch

The public operation `diatonic_note : WrittenKey → Number → Maybe WrittenNote`
uses `degree_semitones : key_mode → Number → Maybe Integer`. These functions
are pure. Degrees 1 through 7 have written spellings. Zero and all degrees
above 7 give Nothing. The tonic and mode must remain independent of the
degree. Major and natural minor differ at the third, sixth and seventh.
The checked host program and the managed DEX export must use the same
source. No new FFI, persisted fields, or unchecked spelling tables.

Compare the original overlapping clauses with one case on degree followed
by a mode choice only where needed. Compare both against retained KeyRows
bytes for the 42 keys, every degree from 0 through 8, and all key pairs.
Use the real generated method body to check size. Keep Android verification
timing separate from code size. Keep the old source as a compiler regression
case even if the app gets a shorter formulation.

For host timing, `phase_trial : Number → (Text, Text) → IO ()` receives
a round number, a phase name and an immutable command. Use the existing
`application_request : Text → Text` and monotonic clock. Require success
and complete byte agreement on validation. Keep the input construction,
Lua, disk, worker scheduling, DEX verification, Views and Android frame
timing outside this estimate.

## Result

The private helper now takes degree first and mode second. The two
independent compilations produced identical 609,368-byte DEX files.
The eight degree decisions and three pairs of mode alternatives compile
to 14 equality branches. The generated method uses 49 registers. Its
predecessor had 1,751 branches and 3,155 registers. The CI plan check
rejects the old method, and the unchanged public key tests reproduce all
2,142 earlier rows. See [the investigation](../../../docs/startup-latency.md)
for the timing evidence and remaining work on the window thread.
