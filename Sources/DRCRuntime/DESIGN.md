# DRCRuntime

## Purpose and Scope
Parent: [DRCEngine](../../DESIGN.md). Compose declared backend capability, request binding and retained evidence.
Children: None.

## Responsibilities and Boundaries
Existing module responsibilities remain governed by the parent package contract;
the detailed change scope here is its electrical-context integration boundary.
Layout geometry, device recognition and physical rule semantics remain lower-owner contracts.

For [generated correlation inputs](../../SPEC.md), the built-in technology
defines the database units and the input factory transfers them to the
generated document before export. The Sky130 Metal1 profile needs two database
units per nanometer to represent half its 3.005 µm wide-metal threshold.
This keeps physical lengths, areas and manufacturing grid unchanged. The
layout importer and exact DRC evaluator consume the declared scale.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [DRCEngine](../../DESIGN.md) | parent | Existing package responsibilities | Unchanged module responsibilities remain defined by package composition | This change owns only context integration |
| [ElectricalContext](../DRCCore/ElectricalContext/DESIGN.md) | depends on | Explicit profile and capability admission | Single authority for portable context semantics | No policy inference or legacy decoding |
| [DRCNative](../DRCNative/DESIGN.md) | depends on | Native profile mapping | Actual execution composition | Capability declaration must match execution |
| [DRCAdapters](../DRCAdapters/DESIGN.md) | depends on | Direct external admission | Existing external backend lane | Unsupported policy fails before I/O |
| [SignoffToolSupport](../../../../Foundation/SignoffToolSupport/DESIGN.md) | depends on | Typed process failure and explicit cleanup handle | Preserve lower failure ownership | Runtime never replaces raw bytes or a pending owner with a string |

## Architecture
```text
request -> capability admission -> bound inputs -> backend -> retained profile check -> artifact commitment
```

## Contracts and Invariants
Admission precedes input capture and backend dispatch. Returned request electrical context must equal dispatched context. Existing request digest commits the required options field; environment digest retains its existing meaning. Corpus remains geometric.

## State, Ownership, and Lifecycle
Context and capability are immutable values. Admission introduces no shared mutable
state, resources or target-dependent isolation. Existing execution owners retain lifecycle.

## Failure, Concurrency, and Constraints
Unsupported context is typed refusal; no inference, decoder fallback or success
substitution is introduced. Existing cancellation and resource limits remain in force.

`DefaultDRCEngine.run` forwards `TimedProcessError.executionFailed` unchanged before
normalizing task cancellation or an expired backend deadline. This precedence also
applies when no cleanup handle is pending: raw stdout/stderr bytes and the original
cause remain caller-visible. A retained cleanup handle is the same lower-owned
instance, and the receiving caller can retry its bounded `close`. Runtime neither
claims cleanup nor discards ownership on the caller's behalf. Other backend errors
retain the existing cancellation/deadline normalization. Successful result admission,
native execution and artifact publication are unchanged.

```text
backend executionFailed(raw bytes, cleanup owner?) -> caller receives same failure
other backend error -> existing cancellation/deadline normalization -> caller
```

## Verification and Change Impact
DefaultDRCEngineTests owns incapable custom refusal and capable custom retained-profile mismatch. Native tests own actual persisted execution.
Test owners: [Native](../../Tests/DRCNativeTests), [Runtime](../../Tests/DRCRuntimeTests),
[Adapters](../../Tests/DRCAdaptersTests). Changes require direct backend and Runtime admission proof.

`DefaultDRCEngineTests` additionally owns expired-deadline and cancelled-task
failure-forwarding counterexamples, with and without a cleanup handle. Its throw-only
backend exercises the actual Runtime boundary; pending ownership uses the existing
Support spawn/handle fixture with a real child, identity comparison and caller retry
through `close`. This is failure composition evidence, not external-tool or process
qualification. Native success, ordinary deadline normalization and backend refusal
remain focused regression owners. Support owns cleanup synchronization and process
group semantics; no new Runtime mutable state or target-specific isolation is added.

For an explicit generated-fixture profile the same unit transfer applies.
The generator owns the new document and expresses dimensions in micrometers.
The technology owns the database scale. The external input branch bypasses
generation. Rule constants in the built-in profile and the file fixture use
the physical areas from the pinned deck identified in the package spec.

### File identity in generated inputs and reuse

The technology factory owns one immutable byte snapshot and its decoded
database. The generated input factory writes the snapshot atomically into
the case directory. This preserves backend-specific fields and prevents
two separate source reads during generation.

Reuse remains a stateless predicate before case execution. Validate each
retained manifest with its own root and signature policy. Match unique
input roles to current file hashes and the generated technology snapshot.
A missing input or failed comparison makes the prior case ineligible. The
normal execution path owns the fresh diagnostic. This adds no persistent
state or transitions. Work scales with the bytes checked, one input at a
time. Generated geometry still depends on the existing spec and generator.

The retained manifest stores a request digest but does not expose a
verifiable antenna-policy bit. A caller requiring antenna rules therefore
takes the existing execution path for every case, including on resume.
