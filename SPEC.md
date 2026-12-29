# DRCEngine requirements

## Tool and agent responsibility

DRCEngine checks a layout against rules and records what it observed. Its caller,
an agent or a person, chooses the layout, rules, waivers, corpus, coverage policy,
changes, retries and acceptance. DRCEngine must remain fully useful to a developer
when no agent exists.

| Subject | Caller decides | DRCEngine returns |
|---|---|---|
| Rule check | Layout, top cell, technology, rules and backend | Violations and a verdict for exactly those inputs, or a typed failure |
| Waiver | Which violations are waived, and why | Deterministic matches against the supplied waiver file, and unused waivers |
| Corpus | Cases, criteria, oracle and coverage policy | Observations, unmet criteria and missing coverage tags or cases |
| Failure | Hypothesis, next change and whether to run again | Observed facts and the conditions that applied |

### Failure facts

A violation reports the rule, kind, layer, region, measured and required values,
related shapes and nets, and waiver state that the check established. Omit a value
that is unknown. No output may propose a geometry, connectivity, rule, density or
waiver change, an edit direction, a repair candidate, a priority or a next step.
The difference between the required and measured values is the caller's to compute.

An unmet corpus criterion, a missing coverage requirement and an oracle
disagreement report what was observed and required. None of them names a case to add
or a run to repeat. An evidence packet carries evidence, readiness, confidence in
that evidence and open diagnostics. It carries no decision hint.

`suggestedActions` is limited to correcting supplied input that violates its
contract. A waiver file issue and a corpus report case ID or artifact path that
cannot be trusted each name exactly one correction. Every other diagnostic leaves
it empty. The run report, run summary, coverage audit and coverage policy have no
such field.

### Operation catalog

The catalog lists only operations with a public DRCEngine entry point. Waivers are
applied inside a run, so waiver review is not an operation. The catalog claims no
artifact or effect that its entry point does not produce.

### Removed commands

`--repair-hints-from-report` is removed without an alias and fails as an unknown
argument.

### Schema versions

| Format | Version | Change |
|---|---:|---|
| Run summary report | 2 | `suggestedFixes` removed |
| Evidence packet | 2 | `decisionHints` and readiness `suggestedActions` removed |
| Corpus coverage audit | 2 | `suggestedActions` removed from the audit and each missing requirement |
| Corpus coverage policy | 3 | `suggestedActions` removed from each requirement |

The run report carries no schema version. Its diagnostics no longer contain
`suggestedFix`, and its result no longer contains `repairHintGeometry`.

### Acceptance

| Owner | Verification |
|---|---|
| Native rules and standard layouts | `NativeDRCBasicRuleTests`, `NativeDRCOverlapRuleTests`, `NativeDRCBackendTests` and `LayoutGDSDRCBackendTests` check the measured, required and region facts of each violation |
| CLI | `DRCToolBoundaryTests` runs real violations through the run, summary, evidence and audit commands and finds none of the removed keys. The removed option fails. |
| Input contract | `DRCToolBoundaryTests` and `DefaultDRCEngineTests` require one named correction for each defective waiver |
| Catalog | `DRCToolBoundaryTests` compares the exact operation identifiers |

## Generated DRC input accuracy

The built-in Sky130 Metal1 correlation profile must represent every active
distance, half-width and area on its exported coordinate lattice. Preserve
the physical polygons, 5 nm manufacturing grid, rule values and expected
native and independent rule IDs. Preserve user supplied files and profiles.
Unrepresentable user inputs remain subject to the existing exact DRC checks.

Verify native clean and failing GDS layouts through the public corpus runner,
then check all six unchanged width, spacing and area cases against Magic.
These observations cover the named profile and cases only. This change is
a stateless selection of database units before serialization.

## Sky130 metal rule correlation

For generated fixtures, the resolved technology supplies the export scale
whether selected by name or file. Only generated documents acquire this
scale. Existing layouts and user profiles are read unchanged. Preserve
explicit decoding failures and exact-grid rejection.

Bind the Metal2 minimum area to 67,600 nm² (Sky130A Magic deck met2.6,
open_pdks c6d73a35f524070e85faff4a6a9eef49553ebc2b). A 260 × 260 nm
rectangle must pass, and 255 × 260 nm must fail with only the area rule.
Use the public runner to compare the same GDS with independent backends.

| Input | Required checks |
| --- | --- |
| MET1 through MET5 | Clean and violating width, spacing and area pairs |
| MET1 through MET4 | Clean and violating wide spacing pairs |
| External profile | Resolve relative to its corpus and use the declared scale for export |
| Magic regression | Preserve the original expected decisions and IDs separately |

Each pair requires the native rule and corresponding deck ID on failure,
empty IDs on success, and both backends completing in budget. This checks
specific geometries and rules only. Attached spacing, angles, cut rules,
marker correspondence and process qualification have separate requirements.

## Cut dimensions on imported GDS

The external correlation profile checks the raw drawing before Magic's
CIF import growth. Use the pinned Sky130A nominal HD technology LEF
(`libs.ref/sky130_fd_sc_hd/techlef/sky130_fd_sc_hd__nom.tlef`, CUT WIDTH,
SPACING and ENCLOSURE ABOVE) with the same revision as the metal tests.

| Layer | Minimum width (nm) | Spacing (nm) | Isotropic upper overlap (nm) |
| --- | ---: | ---: | ---: |
| MCON | 170 | 190 | — |
| VIA1 | 150 | 170 | — |
| VIA2 | 200 | 200 | 65 |
| VIA3 | 200 | 200 | 65 |
| VIA4 | 800 | 800 | 310 |

The 26 single-cell inputs under `ExternalOracle/Cuts` use 2,000 DBU/µm.
Each pair changes a single distance from the stated limit to 5 nm below
the limit. Width changes the horizontal side, spacing changes the gap
between two squares, and enclosure moves the upper metal's left edge.
Both tools must accept the limit and report the corresponding rule below it.
The scope is minimum dimensions and interacting upper covers only. Maximum
cut size, arrays, directional enclosure and absent covers are unverified.
Keep GDS and Magic layout coverage distinct. The built-in generated metal
profile remains separate from this file-based cut correlation profile.

## Spacing of features attached to a large metal plate

The MET1–4 profile follows the pinned Sky130A Magic full-style CIF
operations for m1_large_halo through m4_large_halo on cell-local
rectilinear GDS. Open each layer by shrinking and growing 1.5 µm.
Subtract that opening from its expansion by 0.28 µm for MET1/2 or
0.40 µm for MET3/4. Intersect the remainder with the original layer.
Apply that same spacing to the resulting features. Intermediate masks
are construction layers and do not carry physical width or area rules.

Use the [layout shrink contract](../semiconductor-layout/SPEC.md).
The same touching plate, whole or split at x = 2 µm, must yield the
same active rule IDs and decision on each backend for both spacing cases.
Keep the full Magic style for the comparisons. No global hierarchy or
arbitrary-angle equivalence follows from these cell-local examples.

## Opposing-edge enclosure of raw cuts

Use the pinned nominal HD LEF paired margins for the four sides below,
on separated rectangular cuts in a single cell. The two possible
orientations are alternatives for each individual cut.

| Cut and metal | Smaller and larger margins (nm) | Full Magic rule |
| --- | --- | --- |
| VIA1 lower MET1 | 55, 85 | via.5a |
| VIA1 upper MET2 | 55, 85 | met2.5 |
| VIA2 lower MET2 | 40, 85 | via2.4a |
| VIA3 lower MET3 | 60, 90 | via3.5 |

For each orientation, erode the metal union by the two margins and
subtract the result from the cut mask. Propagate any deficit over its
connected cut. A forbidden marker is the intersection of the two failed
cut sets. Test both exact-limit orientations and two 5 nm shortfalls,
including the case with only adjacent long sides. Keep the actual GDS
and the two expected rule namespaces. The Magic seed schema cannot
carry rectangular erosion margins and must reject that operation.
The direct technology profile supplies both values. This profile does
not qualify arbitrary hierarchy or migrate general LEF import.

## Native flat Magic paint

For explicit magic-layout and inferred .mag inputs the native-gds backend
requires a LayoutTechDatabase with a magicPaint binding. It binds the tech
name, exact magscale pair, integer database units per coordinate, paint
names and all implied physical layers. Use the file stem as top cell.
A deck declaring magicPaint uses paint-space rules and must refuse other
input formats, including the corresponding exported GDS geometry.
Accept the ASCII single-cell rectangle subset only. Reject unknown layers,
missing bindings, malformed headers, scale mismatch, nonpositive rectangles,
integer or coordinate overflow, hierarchy, labels and trailing records as
invalid input. This subset is geometric only. No Magic process is used by
the native reader. Preserve legacy standard-mask, native JSON and the
separate external Magic backend paths.

The pinned sky130A calibration uses magscale 1 2 and 5 nm per coordinate.
Via4 paint on this grid includes 190 nm per side relative to GDS. Its width,
spacing and upper metal overlap thresholds are 1180, 420 and 120 nm in
paint coordinates. Compare the four unchanged VIA4 Magic layouts using
both backends, including exact active IDs and retained byte identity.

## Corpus file identity

For a generated design with a file-based technology, decode the exact
supplied bytes for export and retain those same bytes for backend dispatch.
Only built-in profiles are serialized by the generator. A generated GDS
must fail with a paint-only deck even when the deck also decodes as a
standard technology. Record primary execution failure and no clean verdict.

Resume is eligible only when the existing evidence checks hold and each
verified primary and requested oracle manifest matches the current layout
file, technology and waiver by role, byte count and SHA-256. Generated
layouts retain their existing spec identity and verified retained geometry.
Compare the primary and oracle layout hashes. Missing or stale evidence
takes the existing fresh execution path. Test unchanged reuse, replacement
at the same path, and replay of a legacy normalized technology.

A resume with required antenna rules must satisfy the same admission as
a fresh run. A prior clean verdict without proof of the policy cannot
authorize reuse when the caller requires explicit antenna rules.

## Independent metal edge correlation

Use the ten unchanged Metal1 through Metal5 angle geometries from the
Magic golden cases. Evaluate each with an explicit angle-only technology
derived from its 45-degree x.3a rule and physical layer map. No other
correlation or production deck loses any rule. Require the native angle
identifier and x.3a on violations, empty IDs on clean cases, both retained
inputs, and independent Magic execution. The paired verdict covers only
the isolated angle check. Keep rejecting unsupported multi-rule polygons.

## Native rectangle minimum-cut counts

For a decoded native JSON rule, the required cut count must be a positive,
exactly representable host integer. A fractional, nonpositive or out-of-range
value must produce DRCError.invalidInput before pair evaluation, including
when there are no eligible conductor pairs. The CLI must exit with the input
error status and publish no completed report. A representable large count is
a rule threshold, never a request to allocate that number of cuts.

| Boundary | Evidence |
|---|---|
| Integer range | NativeDRCBasicRuleTests and public native JSON CLI at the greatest fitting binary64 value and first overflow |
| Existing rule semantics | Exact count passes, deficient count reports a violation with required and observed counts |

## Retained DRC report freshness

An age-limited audit qualifies time only when every retained report has a
valid Internet timestamp within the closed interval from checkedAt minus
the age limit through checkedAt. The decision must be independent of input
order, zone offset and fractional-second spelling. The reported generation
time and age must refer to the same source. Preserve fractional check times
so the recorded age can be reproduced at Date precision. Missing, malformed, future and
stale times fail closed. The Swift API and the CLI must agree. Audit
evidence checks and case requirements remain intact.

| Boundary | Verification |
|---|---|
| Initial and included reports | Compare mixed offsets and fractional seconds, exact limits, malformed, missing and future timestamps |
| Report-only composition | No proof of a time range from one stored instant when source times differ |
| Diagnostic counts | Large finite age limits cannot trap on invalid evidence or missing check time |

## Minimum-cut opening identity

The native JSON backend must measure physical openings among the existing
eligible cut rectangles per conductor pair. Overlap and shared edges of
positive length connect transitively. Corner-only contact and gaps keep
openings distinct. Preserve every contributing ID in input order. Compare
the threshold and report the measurement using the same count. Verify duplicates, edge and corner contacts, transitive
bridges, a one-ULP gap and unrelated nets. Standard masks delegate the
corresponding rule to LayoutVerify. Replay both CLI formats with identical,
overlapping, edge-adjacent and separated cuts.

## Native GDS layer mapping against Magic

For the pinned Sky130A deck, hold the entire GDS byte stream constant
within each width group except the LAYER word. Apply the existing export
profile to the original GDS. Check Metal1 through Metal5, GDS 68 through
72 with datatype 20, using the independent full Magic deck.

| Rectangle width in nm | Accepted layers | Required failures |
| --- | --- | --- |
| 135 | None | MET1 through MET5 |
| 140 | MET1, MET2 | MET3 through MET5 |
| 300 | MET1 through MET4 | MET5 |
| 1600 | All five | None |

Use one 32 µm long rectangle on the 5 nm grid at 2,000 DBU/µm. Its
smallest area is 4.32 µm², above the largest minimum area of 4 µm².
Check the exact layer-specific native minimum width and Magic metN.1
identifiers on failures and no error IDs on success. Compare both retained
input hashes with the fixture. Check a swapped Metal1/Metal3 profile as a
negative control. Preserve the original 112 independent cases and ordinary
regression cases, their separate evidence kinds and the audit policy.
This stateless comparison establishes only the five drawing-layer mappings
and these rectangular samples. It grants no cut-count or process qualification.

## Integrity of retained DRC coverage decisions

A saved audit must report satisfied exactly when its missing-requirement
list is empty. A passing corpus assessment alone cannot satisfy the audit.
The global and each family count partition
the corresponding requirements into satisfied and missing. Each family
may account for at most the global missing count. Families can overlap.

The public integrity checker reports typed issues for contradictory
records, including arbitrary decoded Int counts. Preserve the
existing excess-count codes. Verify both statuses, short and excess totals,
integer limits, the retained Magic results and the CLI
writer with DRCCorpusCoverageIntegrityTests and DRCCLIOptionsTests.
