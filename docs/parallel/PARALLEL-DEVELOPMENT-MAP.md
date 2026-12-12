# LicoUp Parallel Development Map

| Related Document | Language / Path | Authority |
|:---|:---|:---|
| **Normative Version** | English (Normative) | Authoritative parallel development map |
| **Localization** | [简体中文](PARALLEL-DEVELOPMENT-MAP.zh-CN.md) | Localized Chinese projection |
| **Architecture** | [docs/architecture/README.md](../architecture/README.md) | Authoritative architecture tiers and vertical slices |
| **Contribution Rules** | [CONTRIBUTING.md](../../CONTRIBUTING.md) | Commit identity, gate, and agent contribution rules |
| **Runbook** | [docs/RUNBOOK.md](../RUNBOOK.md) | Operational checklists and gate execution |
| **Documentation Index** | [docs/README.md](../README.md) | Complete documentation table of contents |

This map tells a developer — especially an autonomous coding agent — which
upcoming feature work can proceed **in parallel** with another developer or
agent currently editing the same repository. It records the repository's
parallel-safety facts: which directories share no files, which files are
global integration bottlenecks that must not be edited by two parties at
once, and where the boundary with the sibling LicoUp-CLI repository lies.

It is a **process map**, not an architecture specification. All architectural
facts are owned by `docs/architecture/README.md` and its children; all
contribution rules are owned by `CONTRIBUTING.md`. This document only maps
where work can safely run concurrently.

---

## 1. Repository Topology

This repository carries the LicoUp desktop client and the tooling that
verifies it:

- **Flutter client** — `apps/desktop/` (contracts, platform services, backend
  services, application use cases, composition, presentation/projections and
  frontend layers).
- **Node tooling and tests** — `tools/scripts/` and `apps/desktop/scripts/`. `docs/`, `schemas/`,
  and `packages/` are low-churn, cross-cutting directories.

The Rust workspace — `crates/licoup/` and the component crates it
integrates — lives in the sibling
[LicoUp-CLI](https://github.com/LicoLand/LicoUp-CLI) component repository,
which owns the Rust build. Desktop reads `productVersion` from
`tools/client-version.json` to select the official stable CLI release
`v<version>`. Build numbers are independent. This repository carries no Rust
sources, so changes here and in LicoUp-CLI never edit the same files.

The two repositories also share the client–native bridge contract:
JSON-RPC 2.0 over stdio to the staged sidecar, the bridge schemas under
`schemas/client_bridge/`, and the Dart contracts under `apps/desktop/lib/src/contracts/generated/`.

```mermaid
flowchart TB
    subgraph CLI["LicoUp-CLI repository (sibling checkout)"]
        NATIVE["Rust workspace — licoup host and component crates"]
    end

    subgraph FLUTTER["This repository — Flutter client (apps/desktop/)"]
        CONTRACTS["contracts/ (domain models + generated)"]
        INFRA["shared/ events/ protocol/ projections/ platform/"]
        BACKEND["backend/features/*/services (CLI command orchestration)"]
        APP["application/features/* + controller/ (use cases)"]
        COMPOSITION["composition/ + application/controller/assembly/ (integration)"]
        UI["frontend/ (widgets) ⇄ presentation/ (semantic bindings)"]
        CONTRACTS --> INFRA --> BACKEND --> APP --> COMPOSITION --> UI
    end

    COMPOSITION <-->|"JSON-RPC 2.0 over stdio"| NATIVE
```

---

## 2. Parallel-Safety Model

Three facts determine whether two work items can run in parallel:

1. **File disjointness** — the two changes touch no common files. This is the
   only hard requirement.
2. **Contract stability** — if a change alters a public surface (an
   application-layer gateway interface, a `schemas/` contract consumed by
   generated code, or a shared tool contract), every consumer of that
   surface must be updated. Contract-breaking work is serial by nature.
3. **Checkout isolation** — the Flutter client and Node tooling build
   independently of the Rust workspace in LicoUp-CLI, so cross-repository
   work never conflicts at the file level.

Rules of thumb:

- **Parallel-safe**: changes confined to one vertical domain slice whose
  files live in that domain's own directories, single-layer changes, UI-only
  changes, and test-only changes in a domain's own test directory.
- **Parallel-unsafe**: any two changes that both touch a global integration
  file (see Section 5), and two changes to the same generated contract file.
- **Serial by dependency**: a change that consumes a new API must land after
  the change that introduces it. The repository convention is to define the
  contract in the owning gateway interface or `schemas/` source first, then
  integrate in `composition/`.

---

## 3. The LicoUp-CLI Boundary

The Rust workspace — including the `licoup` host crate, its command
modules, platform drivers and domain modules — lives in the sibling
LicoUp-CLI repository, which owns the crate-level parallel-safety rules for
Rust work. From this repository's perspective:

- **All LicoUp-CLI work is file-disjoint with all work here.** Two agents
  can hold the two checkouts in parallel with no merge surface.
- **Coordinate the product version, bridge schemas in `schemas/client_bridge/`,
  and generated bridge contracts.** Plan new native methods with the CLI
  implementation and the Dart code that calls them.
- **Rust internals are out of scope for this map.** Crate layout,
  `src/ffi/commands/`, `src/domain/` and `src/platform/` parallel-safety
  are owned by the LicoUp-CLI repository's own documentation.

---

## 4. Flutter Client: Vertical Domain Slices

The Flutter client is organized as **vertical domain slices** crossing the
layers `contracts/` → `platform/` → `backend/features/*/services/` →
`application/features/*` → `projections/` / `presentation/` →
`frontend/features/*`.

Each domain owns its directories in every layer it spans — files from
`skill_hub`, `devices`, and `targets` never overlap:

| Domain slice | `application/features/` | `backend/features/` | `frontend/features/` | `presentation/` + `projections/` | Notes |
|:---|:---|:---|:---|:---|:---|
| **agents / conversations** | `agents/`, `conversations/` | `agents/`, `conversations/` | `agents/` | `agents/`, `conversation/` | Largest slice; spans all layers |
| **devices** | `devices/` | `devices/` | `devices/` | `devices/` | Includes pairing, session custody notices, device cards |
| **skill_hub** | `skill_hub/` | `skill_hub/` | `skill_hub/` | `skill_hub/` | Full vertical slice |
| **settings** | `settings/` | `settings/` | `settings/` | `settings/` | Update, resource usage, log export |
| **targets** | `targets/` | — | `targets/` | `targets/` | |
| **agent_hub** | `agent_hub/` | — | `agent_hub/` | `agent_hub/` | |
| **projects** | `projects/` | — | `projects/` (top-level `frontend/`) | `projects/` | |
| **collaboration** | — | — | `collaboration/` | `collaboration/` | Frontend-side slice |
| **plugin_management** | `plugin_management/` | — | `plugin_management/`, `plugin_window/` | `plugin_management/`, `plugin_window/` | Adapter plugins |
| **models** | `models/` | — | `models/` | `models/` | LLM gateway lifecycle |
| **runtime_control** | `runtime_control/` | — | `runtime_control/` | — | |
| **continuous_assistant** | — | — | `continuous_assistant/` | — | Frontend-only slice |
| **layout** | `layout/` | — | `layout/` (top-level `frontend/`) | `layout/` | Presentation layout registry |
| **navigation** | `navigation/` | — | (shell hooks) | — | |
| **catalog_convergence** | `catalog_convergence/` | — | (settings status card) | — | |
| **mcp** | `mcp/` | — | — | — | Application-layer only |
| **messaging** | `messaging/` | — | — | — | Application-layer only |

Within one slice, layer boundaries are the natural seams: the
application-layer gateway interfaces in
`application/features/<domain>/contracts/` are the contracts that `backend/`
services and `composition/` adapters must honor. Freeze the gateway
interface, and each layer's implementation can proceed in parallel.

Highest-parallelism, lowest-risk work: single-layer domains (`mcp`,
`messaging`, `navigation`, `catalog_convergence`, `continuous_assistant`),
pure UI work in `frontend/features/`, and thin
`presentation/`/`projections/` surfaces.

---

## 5. Global Integration Bottlenecks (Do Not Parallelize)

The following files are touched by nearly every domain. Two concurrent changes
must never both edit them; assign them to one owner or serialize them:

| File | Why it is a bottleneck |
|:---|:---|
| `apps/desktop/lib/src/application/controller/client_controller.dart` | Root controller aggregating all domains |
| `apps/desktop/lib/src/composition/built_in_layout_composition.dart` | Sole file allowed to assemble renderer ownership surface bundles |
| `apps/desktop/lib/src/application/controller/assembly/*_component_assembly.dart` | Per-domain assembly points, but co-located and cross-referenced |
| `apps/desktop/lib/src/application/controller/client_component_assembly.dart` | Component assembly root |
| `apps/desktop/lib/src/contracts/generated/*` | Dart bridge contracts — serialize changes to the same type |
| `schemas/client_bridge/` and `tools/client-version.json` | Serialize changes to shared bridge schemas and the product version |
| `tools/scripts/verify-capability-scope.mjs` | Scoped verification plan |
| `docs/README.md` | Documentation index — every new doc adds a line here |

Land a schema change together with the corresponding Dart type and its contract test.

---

## 6. Cross-Repository and Generated-Contract Rules

- Desktop uses JSON-RPC 2.0 over `licoup serve --stdio`. Publish the stable CLI that supplies a new method before packaging Desktop at the same product version.
- Keep the Dart types in `apps/desktop/lib/src/contracts/generated/` in sync
  with the schemas in `schemas/client_bridge/` and the matching CLI. Serialize
  changes to the same contract so its consumers agree on one wire shape.
- When a feature needs a new client-bridge contract, define the schema in
  `schemas/client_bridge/` and keep its Dart consumers in sync. Methods owned by the native protocol registry reach this
  repository through the matching LicoUp-CLI release.

---

## 7. Test Suites and Their Parallelism

Tests are organized by domain and are file-disjoint just like source:

- **Flutter widget/unit tests** — `apps/desktop/test/` (400+ files) mirror
  the domain slices: `agent_conversation_*`, `skill_hub_*`, `devices_*`,
  plus per-slice subdirectories (`devices/`, `messaging/`, `layout/`,
  `agent_usage_timeline/`, `goldens/`).
- **Node contract tests** — `apps/desktop/scripts/package-client/*.test.mjs`
  checks packaging, and `tools/scripts/macos-release/release.test.mjs` checks
  the macOS release contracts.
- **Rust and product end-to-end suites** — live in the LicoUp-CLI repository
  with the workspace they test.

Use `npm run verify:scoped -- --plan` to see which local checks a change selects.

For parallel development, the rule is: a domain's tests live in that domain's
test directories, so test work parallelizes with the same boundaries as source
work. The one shared exception is `apps/desktop/test/flutter_test_config.dart`
and any golden-file manifest updates — treat them as serial.

---

## 8. Concrete Parallel Work Combinations

### 8.1 Ready to parallelize (file-disjoint today)

| Work item A | Work item B | Why they do not conflict |
|:---|:---|:---|
| Flutter `devices` slice (application + frontend + backend) | Flutter `skill_hub` slice | Zero overlapping files across all layers |
| Flutter `agents` slice UI (`frontend/features/agents/`) | Flutter `settings` slice | Disjoint feature directories |
| `application/features/mcp` (single-layer) | `application/features/messaging` (single-layer) | Application-layer only, disjoint |
| Flutter UI work in `frontend/features/*` | Any change in the LicoUp-CLI checkout | Different repositories; coordinate the product version and bridge contracts |
| Domain test work (`apps/desktop/test/skill_hub_*` etc.) | Any other domain test work | Test files mirror domain slices |
| Documentation work | Any non-documentation work | `docs/` is disjoint from code directories |

### 8.2 Require sequencing (do not parallelize)

| Work item A | Work item B | Why they conflict |
|:---|:---|:---|
| Two changes to the same type in `contracts/generated/` | each other | Generated files are single-writer |
| Two changes editing `client_controller.dart` / `built_in_layout_composition.dart` | each other | Global integration files |
| A gateway-interface public API change | Any `composition/` work consuming that API | Consumer must land after (or with) the API change |
| A `schemas/` contract change | Any other change to the same Dart type | Contract change and its generated files land together |
| A `productVersion` change in `tools/client-version.json` | Another change targeting a different CLI version | Desktop and CLI must share one product version |

---

## 9. Working with Another Active Agent

When you detect that another developer or agent is currently modifying the
repository:

1. **Check the map first** — identify which slice the other party's change
   set touches (by file paths), then pick work that is file-disjoint per
   Sections 4–5 and 8.1.
2. **Never share the bottleneck files** (Section 5). If your planned change
   touches one, either wait for the other party or coordinate explicitly.
3. **Prefer contract-first changes** — introduce or extend a gateway
   interface or `schemas/` contract, then integrate. This turns serial
   dependency into two parallel implementations against a frozen contract.
4. **Respect the contribution identity rules** of
   [CONTRIBUTING.md](../../CONTRIBUTING.md): every commit carries exactly one
   verified human identity; an agent may assist but never replace, overwrite,
   or claim the developer's authorship, and repository hooks must not be
   bypassed.
5. **Verify before handing off** — run the relevant gates for your slice
   (check documentation links and run the affected client tests; for native
   contracts, include the CLI process contract test against the selected sidecar)
   so the integration point is never double-broken. Gate details live in
   [docs/RUNBOOK.md](../RUNBOOK.md).
