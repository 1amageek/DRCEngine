# SourceAntenna

## Purpose and Scope
Parent: [DRCNative](../DESIGN.md). No children. Own the explicit source-bound partial antenna numerical lane. Physical source interpretation, qualification, mutation and artifact publication belong to callers. Existing rectangle laws remain separate and unchanged.

## Responsibilities and Boundaries
Borrow exact integer rectangle geometry, source fabrication order, cut relations, terminal identity/areas and selected scalar/PWL laws. Rebuild connectivity for each fabrication prefix; aggregate each uniquely attached terminal once. Do not infer absent diffusion, pin coverage, oxide, source order or measured-stage readiness. The caller proves source completeness and actual routed target admission.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [DRCNative](../DESIGN.md) | parent | Native numerical owner | Adds one explicit typed lane | No legacy rule reinterpretation |
| [RepairMeasurement](../../../../PhysicalDesignEngine/Sources/PhysicalDesignCore/RepairMeasurement/DESIGN.md) | used by | Source projection and measured target admission | Caller lowers facts and persists returned evidence | Admission alone is not a measurement |

## Architecture
```text
borrowed source-bound values + cumulative caller budget
  -> validate -> prefix contact graph -> components -> terminal identity attachment
  -> gate-bearing: exact integer conductor union -> scalar/PWL threshold -> Codable measurements
  -> no gate at prefix: Codable non-gate component witness (no numeric ratio)
```

## Contracts and Invariants
Only partial OXIDE1 surface, cut-area and sidewall laws are supported. Coordinates are integer DBU, unitsPerMicron is positive; areas/perimeters use checked UInt64 DBU products/sums before unit conversion. Same-layer contact needs positive edge or area, cross-layer cut contact needs positive area and an explicit adjacent conductor relation. Future layers never connect prefix components. Net labels and pins never conduct between islands. A terminal touching multiple prefix components is unsupported. Input source coverage is complete: nil gate area means a caller-established non-gate terminal, never unknown or missing required gate data. A target component with no positive attached gate area is retained as a `NonGateComponent` witness with rule/stage/net/record/terminal identity and reason `noGateAtPrefix`; it has no numeric ratio or pass value. Every rule and target net still requires at least one gate-bearing measured component, otherwise evaluation is unsupported. Scalars are finite/nonnegative; PWL inputs are finite/nonnegative, strictly increasing, outputs finite/nonnegative, and only inclusive knot-domain interpolation is allowed. Zero limits use the direct ratio comparison. No clamp or extrapolation. Raw absence interpretation remains with the caller.

## Runtime Flows
Each rule selects its fabrication prefix, rebuilds component membership, and measures only that rule's layer. Gate/diffusion sums are per physical component, never per whole net. Non-gate prefix components skip union/threshold/ratio arithmetic and do not satisfy measured coverage. A later prefix may connect such an island to a gate and then measure the joined component normally. Return explicit numeric zero for an observed zero numerator only when a gate-bearing component exists. No measurements or unknown coverage is not a passed target.

## State, Ownership, and Lifecycle
Input is borrowed for synchronous evaluation. Caller owns one mutable budget across all evaluations. Work/storage credits are cumulative, including failed calls; storage entries conservatively charge allocation/output count rather than claiming allocator bytes. No shared mutable state, I/O or retained callbacks.

## Failure, Concurrency, and Constraints
Typed invalid, unsupported, arithmetic overflow, quota and cancellation failures never return clean results. A mathematically positive numerator, ratio or interpolated threshold that underflows binary64 is an explicit unsupported numeric range, never observed zero. Every variable-size allocation and sort is admitted; pair probes, union sweep, terminal attachment, output and PWL traversal share the budget and cancellation callback. Measurements and non-gate witnesses share one maximumResults cap and cumulative output storage budget. Caller maps its deadline into cancellation and retains the failure reason externally.

## Verification and Change Impact
[SourceAntenna tests](../../../Tests/DRCNativeTests/SourceAntennaTests.swift) own exact rectangle/L-shape/hole area/perimeter, prefix isolation, disconnected same-net diffusion, terminal-once identity, corner/cut contact, knot endpoints/outside-domain, quota/cancel and checked overflow cases. Exact retained H-prefix floating branch geometry and later-prefix gate connection verify non-gate identity without fabricated numeric zero; all-non-gate targets remain unsupported and both result kinds consume the same cap. Physical integration owns actual API/CLI evidence, source coverage, mutation and full lifecycle tests. No foundry qualification follows from these fixtures.
