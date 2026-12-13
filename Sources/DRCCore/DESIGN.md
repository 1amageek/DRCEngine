# DRCCore

## Purpose and Scope
Parent: [DRCEngine](../../DESIGN.md). Own portable DRC request, backend capability and typed preflight. Electrical context is owned by the child component.
Children: [ElectricalContext](ElectricalContext/DESIGN.md)

## Responsibilities and Boundaries
Existing module responsibilities remain governed by the parent package contract;
the detailed change scope here is its electrical-context integration boundary.
Layout geometry, device recognition and physical rule semantics remain lower-owner contracts.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [DRCEngine](../../DESIGN.md) | parent | Existing package responsibilities | Unchanged module responsibilities remain defined by package composition | This change owns only context integration |
| [ElectricalContext](../DRCCore/ElectricalContext/DESIGN.md) | child | Explicit profile and capability admission | Single authority for portable context semantics | No policy inference or legacy decoding |
| [DRCRuntime](../DRCRuntime/DESIGN.md) | used by | Dispatch and retained profile truth | Actual execution composition | Capability declaration must match execution |

## Architecture
```text
request + supported contexts -> typed admission -> backend dispatch
```

## Contracts and Invariants
DRCRequest.validateElectricalContext consumes the required backend capability. No backend-ID inference or protocol capability default is provided. Unsupported requests fail before input capture. Existing request validation remains separate.

## State, Ownership, and Lifecycle
Context and capability are immutable values. Admission introduces no shared mutable
state, resources or target-dependent isolation. Existing execution owners retain lifecycle.

## Failure, Concurrency, and Constraints
Unsupported context is typed refusal; no inference, decoder fallback or success
substitution is introduced. Existing cancellation and resource limits remain in force.

## Verification and Change Impact
DRCRequestValidationTests owns codec and capability refusal; Native and Runtime own actual execution.
Test owners: [Native](../../Tests/DRCNativeTests), [Runtime](../../Tests/DRCRuntimeTests),
[Adapters](../../Tests/DRCAdaptersTests). Changes require direct backend and Runtime admission proof.

### Coverage audit time interval

The auditor accepts all inputs together via audit(primaryReport:includedReports:...).
The combiner retains each original spelling until it selects the controlling
instant for this check. Parse each timestamp with an explicit zone. Under an
age policy the newest instant controls if it is in the future. Otherwise the
oldest controls. This is equivalent to testing both endpoints of the permitted
interval. Missing or malformed time prevents freshness. Ties use lexical order
only between spellings of the same instant. No policy means no time gate.
The reduction uses constant extra space and one pass over the report list.

| Consumer | Time guarantee |
|---|---|
| Multi-report audit | One controlling timestamp and its age for the specified check only |
| Standalone combine | The v2 single timestamp is retained for one common instant. Different source instants yield nil because a later check needs both bounds. Reuse the original reports for a fresh audit. |
| Single report audit | Existing generatedAt and checkedAt contract |

The policy compares finite ages directly. Integer diagnostics express truncated
nonnegative seconds, saturating at Int.max outside the display range.
All values are local to a synchronous audit. No persistence schema, shared
storage or lifecycle changes. See [acceptance](../../SPEC.md#retained-drc-report-freshness).
