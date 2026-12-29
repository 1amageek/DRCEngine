# DRCEngine

DRCEngine provides typed design-rule checking over canonical or standard layout
inputs, with native Swift and explicitly selected external backends.

## Responsibility

| DRCEngine owns | DRCEngine does not own |
|---|---|
| DRC requests, violations, verdicts, waivers, and diagnostics | Canonical layout editing or DesignDatabase persistence |
| Native rule execution and standard-input adaptation | Generic process-tree execution or PDK discovery |
| Foundry rule import/inspection and backend capability reporting | Tool trust issuance or release policy |
| Immutable DRC artifacts and Agent-readable evidence | Workspace ledger or FlowRuntime orchestration |

`semiconductor-layout` owns layout semantics, `swift-mask-data` owns format codecs,
and `SignoffToolSupport` owns process safety and PDK location. Xcircuite composes the
selected DRC executor and retains exact evidence.

## Public products

| Product group | Role |
|---|---|
| `DRCCore`, `DRCNative` | Domain contracts and native checking |
| `DRCFoundryImport`, `DRCParsers` | Rule/deck import and report parsing |
| `DRCAdapters`, `DRCRuntime` | Backend execution and lifecycle |
| `DRCPersistence` | Immutable artifacts |
| `DRCEngine` | High-level composition |
| `DRCCLICore`, `drcengine` | CLI surfaces |

## Start here

```bash
swift build
swift run drcengine --help
```

## Documentation

- [Detailed backend and CLI reference](docs/reference.md)
- [Design](DESIGN.md)
- [Requirements](REQUIREMENTS.md)
- [Current work](REMAINING_TASKS.md)
