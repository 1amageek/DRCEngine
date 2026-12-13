# DRCNative

## Purpose and Scope
Parent: [DRCEngine](../../DESIGN.md). Map explicitly selected electrical context to the existing native layout owner while preserving original physical mask and technology.
Children: [SourceAntenna](SourceAntenna/DESIGN.md).

## Responsibilities and Boundaries
Existing module responsibilities remain governed by the parent package contract;
the detailed change scope here is its electrical-context integration boundary.
Layout geometry, device recognition and physical rule semantics remain lower-owner contracts.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [DRCEngine](../../DESIGN.md) | parent | Existing package responsibilities | Unchanged module responsibilities remain defined by package composition | This change owns only context integration |
| [ElectricalContext](../DRCCore/ElectricalContext/DESIGN.md) | depends on | Explicit profile and capability admission | Single authority for portable context semantics | No policy inference or legacy decoding |
| [DRCRuntime](../DRCRuntime/DESIGN.md) | used by | Dispatch and retained profile truth | Actual execution composition | Capability declaration must match execution |
| [LayoutVerify](../../../semiconductor-layout/Sources/LayoutVerify/DESIGN.md) | depends on | Explicit device preparation and full-mask rules | Existing native geometry owner | Raw mask and technology remain unchanged |
| [SourceAntenna](SourceAntenna/DESIGN.md) | child | Bounded source-bound partial antenna measurements | Fabrication-prefix component and numeric law owner | Explicit typed lane; legacy rectangle laws are unchanged |

## Architecture
```text
options context -> LayoutElectricalContext -> full-mask DRC + prepared electrical snapshot
```

## Contracts and Invariants
LayoutGDSDRCBackend supports geometric and deviceAwareMOS for standard masks and LayoutDocument JSON. NativeDRCBackend rectangle JSON supports geometric only. Both direct public run paths admit capability before input I/O. Device preparation failures remain blocking diagnostics.

## State, Ownership, and Lifecycle
Context and capability are immutable values. Admission introduces no shared mutable
state, resources or target-dependent isolation. Existing execution owners retain lifecycle.

## Failure, Concurrency, and Constraints
Unsupported context is typed refusal; no inference, decoder fallback or success
substitution is introduced. Existing cancellation and resource limits remain in force.
An empty physical input is invalid, not a clean mask. The rectangle lane retains
all twenty native rule kinds and the supplied common length unit. The standard
lane preserves the lower owner's units, source-bound terminal contracts and exact
geometry behavior. Required antenna rules remain explicit admission.

## Verification and Change Impact
LayoutGDSDRCBackendTests owns same-GDS paired profiles, real metal bypass, unsupported preparation and persisted native execution. NativeDRCBackendTests owns direct refusal.
Test owners: [Native](../../Tests/DRCNativeTests), [Runtime](../../Tests/DRCRuntimeTests),
[Adapters](../../Tests/DRCAdaptersTests). Changes require direct backend and Runtime admission proof.

### Flat Magic paint

LayoutGDSDRCBackend decodes the layout technology and paint map from
the same technology bytes. MagicPaintReader owns a single input and
builds a LayoutDocument in the declared units. The accepted language is
a fixed header (magic, tech, magscale, timestamp), named paint sections
and rect records followed by one end section. Whitespace separates
tokens. Validate the scale pair and layer IDs before materialization.
A contact contributes to each physical plane listed in its mapping.
The profile supplies positive file-byte and expanded-shape limits.
Read at most the byte limit plus one, count all implied shapes before
appending, and poll task cancellation between records. The limit covers
the importer. Execution provenance and downstream DRC retain their own
bounds. Missing or unsupported records fail before a verdict.

### Exact edge admission

The pinned LayoutVerify [edge contract](../../../semiconductor-layout/Sources/LayoutVerify/ExactDRCGeometry/DESIGN.md)
owns the isolated angle decision. DRCEngine passes the complete technology
and geometry unchanged and keeps all other rule paths on the full kernel.
Independent correlation uses a dedicated file profile per metal with the
same physical mapping as the export profile. The retained report must
distinguish angle violations from unsupported geometry diagnostics.

### Native rectangle minimum-cut counts

NativeDRCMinimumCutContext validates the decoded Double once before selecting
conductor pairs. Exact positive Int conversion is the admission condition.
The number of observed cuts bounds storage. The required count only enters
comparison and the nonnegative diagnostic deficit. Invalid input propagates
through NativeDRCBackend without constructing a result. There is no change to
the native JSON schema, the standard-mask lane or shared state. See
[minimum-cut acceptance](../../SPEC.md#native-rectangle-minimum-cut-counts).

### Physical openings

NativeDRCMinimumCutContext counts components of the eligible rectangles in
the native Double domain, without grid rounding. Sweep by lower X and join
active rectangles with overlapping interiors or a shared segment. Keep
source-order evidence separate from the count. Per pair, transient storage
is linear in eligible rectangles. Work is sorting plus active pair checks
and disjoint-set operations. No new state crosses a call boundary.
Standard-mask counting stays with LayoutVerify and its integer geometry.
See [opening identity](../../SPEC.md#minimum-cut-opening-identity).
