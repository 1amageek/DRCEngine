# DRCEngine Design Contract

## Purpose and Scope
DRCEngine is the independent DRC package in the [LSI system](../../DESIGN.md).
It evaluates native physical and antenna rules or records an explicitly selected
external tool's observations. The affected module authorities are the direct
children indexed below; existing foundry-import, parser and persistence paths
retain their package contracts.

## Responsibilities and Boundaries
DRCEngine owns typed requests, backend admission, native/external execution,
raw diagnostics, waivers and verifiable result artifacts. Layout geometry and
device recognition remain semiconductor-layout responsibilities. ToolQualification
and the composing flow policy decide tool trust and signoff eligibility.
Xcircuite and DesignFlowKernel own project, candidate and approval lifecycle.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [LSI](../../DESIGN.md) | parent | Standalone signoff composition | Package context | Native correctness does not imply production qualification |
| [DRCCore](Sources/DRCCore/DESIGN.md) | child | Requests and backend admission | Shared typed contract | New wire fields are required |
| [DRCNative](Sources/DRCNative/DESIGN.md) | child | Standard-mask and rectangle-layout execution | Native primary backend | Input formats have distinct capabilities |
| [DRCAdapters](Sources/DRCAdapters/DESIGN.md) | child | External execution and explicit refusal | Optional external observations | Unsupported semantics cannot be ignored |
| [DRCRuntime](Sources/DRCRuntime/DESIGN.md) | child | Dispatch and retained request truth | Execution composition | Retained context must match actual dispatch |
| [DRCCLICore](Sources/DRCCLICore/DESIGN.md) | child | Typed command intake | Developer and Agent operation | Invalid input refuses before execution |
| [LayoutVerify](../semiconductor-layout/Sources/LayoutVerify/DESIGN.md) | depends on | Exact physical geometry and prepared electrical snapshot | Native rule owner | Electrical interpretation does not replace the full mask |
| [CircuiteFoundation](../../Foundation/CircuiteFoundation/DESIGN.md) | depends on | Engine, artifact and provenance vocabulary | Cross-package floor | A URL alone is not attested evidence |
| [Xcircuite](../../Platform/Xcircuite/DESIGN.md) | used by | Candidate-bound signoff execution | Flow composition | Exact source and request artifacts must be retained |

## Architecture
```mermaid
flowchart TD
    CLI["CLI / typed caller"] --> Core["DRCCore request"]
    Core --> Runtime["Capability preflight / dispatch"]
    Runtime --> Native["DRCNative"]
    Runtime --> External["DRCAdapters"]
    Native --> Layout["LayoutVerify full mask + electrical snapshot"]
    Layout --> Result["DRCResult / structured diagnostics"]
    External --> Result
    Result --> Artifacts["Persisted request / report / verified manifest"]
    Artifacts --> Flow["Flow policy / Agent / human review"]
```

## Contracts and Invariants
The [ElectricalContext authority](Sources/DRCCore/ElectricalContext/DESIGN.md)
owns profile values and admission. Callers select their intended electrical
semantics explicitly; backends declare support and retain the dispatched request.
Physical geometry, technology and rule thresholds remain the original inputs.
A clean verdict requires evaluation under the requested contract; missing capability,
unsupported preparation and real physical shorts remain explicit failures.

`DRCExecuting` refines `CircuiteFoundation.Engine` with DRC request/result types.
`DefaultDRCEngine.execute` is the protocol entry point; `run` supplies DRC-specific
cancellation and timeout controls. `DRCRequest.designObjectReference()` preserves
the top-cell identity. Result URLs become ArtifactReferences only after digest
and byte-count attestation. Existing request commitment includes all options.

An ARC kernel is not foundry-rule validation. Missing required antenna rules or
external qualification evidence remains blocked. Existing geometric corpus
requests keep their declared authority; this change adds no corpus profile override.

## Runtime Flows
Typed input is validated and admitted against the chosen backend before capture
or backend I/O. Native standard-layout execution composes the lower physical and
electrical contracts. Runtime checks result/request identity before persistence;
artifact consumers verify bytes and request commitments before using evidence.
Mutable input bytes are always copied into content-addressed retained locations,
including inputs inside the output directory. Each run has unique report/manifest
names; failed publication removes its unpublished output files and reports cleanup
failure explicitly. Per-run state remains local; prior artifact bytes survive retry.

## State, Ownership, and Lifecycle
Profile and capability are immutable values. Backend/runtime owners retain their
existing per-run resources, cancellation, shutdown and artifact lifetimes. The
context change introduces no shared mutable state or target-specific isolation.

## Failure, Concurrency, and Constraints
Unsupported capability, invalid wire values, device preparation refusal and
retained-profile mismatch remain typed failures or existing blocking diagnostics.
Source bytes and artifacts use existing bounded capture and execution policies.
No decoder fallback, label-based inference or silent profile substitution is used.

## Verification and Change Impact
Core and Runtime tests own codec, admission and retained-request truth. Native
tests execute the same standard mask under paired contexts, preserve a real metal
bypass short and refuse unsupported device preparation. CLI tests execute actual
commands and verify persisted options/request digests and before-I/O refusal.
The [same-candidate owner](../../Platform/Xcircuite/Tests/PhysicalInverterPhysicalCandidateFlowTests/DESIGN.md)
executes the original 92 PATH mask through all five feedback stages and subsequent
human review, CAS and retention/collection. These are native CPU proofs; they do
not establish foundry/process/corner, distributed-RC, Metal, WASM or Embedded qualification.

## Corpus observation contract

The observation exporter and verifier share current schema version 2. The existing
version-1 value representation remains explicitly accepted alongside version 2;
unknown versions refuse verification. Acceptance does not add decoding support for
an unavailable older Foundation artifact representation. Report content identity
is independent of its workspace-relative locator. Export validates locator bytes;
verification resolves the locator within the actual report directory, rejects
symlink escape and compares the canonical supplied report URL. Signed payload,
report digest/byte count and observation agreement remain required.

[DRCCorpusObservationVerifierTests](Tests/DRCCLICoreTests/DRCCorpusObservationVerifierTests.swift)
and signed/failed-corpus CLI regressions own version, locator, tamper and signature
success/refusal evidence. This is development evidence, not process qualification.

## Historical Dependency Revision Compatibility

Layout `dff91543bde691909418d87a784ca2412323048b` adopts Mask
`83c926044838fe12f579bc9d2526a8e55899fa60` and its separate strict DEF source
intake. This package retains its existing DRCNative implementation and LayoutIO
composition; the lower [Layout compatibility contract](../semiconductor-layout/DESIGN.md#historical-dependency-revision-compatibility)
owns that adoption. Native DRC regression with the exact normal dependency graph
verifies consumption, without granting routed PEX admission or changing rules,
geometry, process or qualification scope.

Foundation `c952ac5` preserves the consumed Core, Foundation conversion and Crypto
source trees; added Linux FileSystem support retains the existing macOS contract.
Layout `fb5b979` and its Mask `272a877` dependency preserve production and test
sources from the previously verified `f66c9b0` and `c00511a` revisions.
At compatibility adoption `3e542de`, DRCEngine production and test sources remained
unchanged from `122f5a7`. Subsequent failure forwarding is owned by
[DRCRuntime](Sources/DRCRuntime/DESIGN.md), with its separate
[Runtime proof](../../.verification/runs/s3-stageIII-20261013-2e1f3af7/drcr-engine-failure/completion.json).
Native adoption verifies clean standard-mask execution and exact-geometry refusal
through the existing backend and actual CLI, retaining published artifact byte
integrity. Existing rule and corpus evidence retains its original scope.
Exact pins, source hashes and consuming results belong to the
[compatibility evidence](../../.verification/runs/s3-stageIII-20261013-2e1f3af7/s3m-drc/completion.json).
This is macOS CPU compatibility, not process, Metal or release qualification.

## Coverage decision consistency

DRCCorpusCoverageAuditor derives status from the missing list, and assigns
each policy requirement to exactly one of two counts. The public integrity
check enforces the [same partition](SPEC.md#integrity-of-retained-drc-coverage-decisions)
on both decoded and in-memory records. For nonnegative counts the sum
either fits and must equal the total, or exceeds Int.max and therefore
exceeds every representable total. Negative counts already have individual
issues and need no addition. Compare families individually to the global
missing count, since one requirement can concern several families.
The CLI applies the check before publication. Schema, policy, provenance,
time limits and ownership are unchanged. This linear consistency check
neither authenticates an audit nor replaces independent source replay.

## Source Distribution Boundary

The root MIT license applies to this package's owned source and documentation,
with explicit owner authorization. Third-party source, dependency licenses,
external tools, model/PDK inputs and their original notices retain their own
terms; this grant does not relicense those materials. Existing source and
resource bytes and any third-party headers remain intact.

This isolated source selection does not establish dependency availability,
execution qualification or process/signoff readiness. Dependency revision
alignment and the consuming public-graph verification are separate gates.

## Public Prerequisite Dependency Floor

Historical baseline at 00467d1. The current graph is defined below.

This source selection preserves all production, test, fixture and resource bytes
and modes at `fc33b9d175c7c39966d88ede6861c195168fca87`. Only exact public
dependency pins, generated lock, distribution documentation and the authorized
owned-code MIT license differ from the selected source. Original third-party
headers, resources and dependency licenses retain their authority.

| Dependency | Public exact revision |
|---|---|
| CircuiteFoundation | exact `26.1021.1` (`7b5ab9cfcd89eccd04e98fb8355bd8ed4d5596c3`) |
| SignoffToolSupport | `e15ea6cd60ca1957297aafbba839e51a478d735e` |
| semiconductor-layout | `3dc3e731cdf7135ee6285a36c16e7caafd6cd9bf` |

### Historical Stable Dependency Alignment (26.1021.0)

The prior stable successor started from the sole public parent
`05724746320b56c41fc40c1bfe3366015ad54d65`. It preserves all implementation,
test, resource, license and file-mode bytes. The Foundation stable release is
selected above together with the published matching Layout successor. Canonical
resolution must establish this exact public graph before focused qualification.
The tracked lock is regenerated from that graph, rather than edited by hand.
Existing finite numerical
evidence retains its original scope; it does not prove the new graph compiles.

Fresh canonical HTTPS resolution must use clean source-control checkouts without
local paths, mirrors or edited overrides. The generated lock records the actual
transitive public mask, Crypto and ASN1 revisions. This adoption changes no
numerical law, typed admission, result model, quota or cancellation contract.

The finite native prerequisite profile compiles/links the original DRCNative test
product and executes only the 13 original `SourceAntennaTests`. They exercise
exact integer rectangle union/area/perimeter, fabrication-prefix connectivity,
terminal identity, scalar/PWL laws, no-gate witnesses, overflow/underflow and
cumulative budget/cancellation refusal. The owning numerical contract remains
[SourceAntenna](Sources/DRCNative/SourceAntenna/DESIGN.md); callers still prove
source completeness and physical input projection. No foundry signoff, external
oracle correlation, full DRC/CLI lifecycle, Metal/editor or whole-package
production qualification follows from this finite prerequisite evidence.

## Foundation 26.1021.1 Metadata Successor

This successor starts from public parent
`09419c209f05c1a495a835ee309cd1f10f40b3c5`. It preserves all 226 nonmetadata
tracked entries, including production, tests, resources, licenses and modes.
Only this design, README, the existing Foundation/Layout dependency literals and
the generated lock change. SignoffToolSupport remains unchanged. No dependency,
numerical law, API, schema, quota or cancellation behavior is added.

Fresh canonical HTTPS resolution establishes the six-dependency graph using the
public revisions in the historical floor table, without path dependencies, mirrors
or edited checkouts. The generated lock is evidence of that resolved graph.
The prior 13 SourceAntenna test declarations retain their original Foundation
26.1021.0 graph and finite scope; this metadata qualification runs no build or
runtime test and does not relabel that evidence as a new-graph execution.
The final Physical consumer owns composed behavioral qualification on its new
public graph. Publication requires source/mode preservation, canonical graph
verification and review of the four metadata paths before a normal main push.

## Native verification dependency graph

This integration retains the upstream Foundation and SignoffToolSupport pins.
The manifest selects semiconductor-layout `e26374997d52a1693312b2c068be17f488df84dd`
for the cell-local morphology, angle and physical cut contracts used by
[DRCNative](Sources/DRCNative/DESIGN.md). Package.resolved binds all six
source checkouts. Verify the [current contracts](SPEC.md) on this graph,
including the native and Magic decisions and retained input digests.
Independent rule comparisons cover only the named cases and deck.
