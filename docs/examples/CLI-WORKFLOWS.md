# Lico CLI Workflow Examples

[Documentation](../README.md) · [Runbook](../RUNBOOK.md)

These examples project the implemented native CLI surface. The command dispatch
and contract tests under `crates/lico/src/bin/` (Lico-CLI) are
authoritative.
All values below are placeholders; do not substitute real credentials, private
addresses, device identifiers, or runtime payloads in committed examples.

## Discover local agents

```bash
lico targets scan
```

The result stays in the client-owned local target cache.

## Read local conversation history

```bash
lico conversations list --agent <agent-id>
```

This is a read-only history projection. The semantic response contract is
defined by
[`packages/contracts/client/semantic-conversation.schema.json`](../../packages/contracts/client/semantic-conversation.schema.json).

## Inspect or remove a local skill

```bash
lico skill list --agent <agent-id> [--skill-root <local-skill-root>]
lico skill get <skill-id> --agent <agent-id> [--skill-root <local-skill-root>]
lico skill delete plan --skill <skill-id> --path <exact-local-skill-path>
```

Apply removal only with the exact confirmation returned by the plan:

```bash
lico skill delete apply \
  --skill <skill-id> \
  --path <exact-local-skill-path> \
  --confirmation <plan-confirmation>
```

Lico never downloads or installs a skill. Removal validates the existing local
package and moves its exact directory to the system Trash.

## Preview a local conversation backup

```bash
lico snapshots archive jobs preview \
  --selection-mode exact-keyword \
  --query <exact-keyword> \
  --path <destination-dir>
```

Apply only the exact returned preview binding:

```bash
lico snapshots archive jobs create \
  --selection-mode exact-keyword \
  --query <exact-keyword> \
  --path <destination-dir> \
  --plan-binding <preview-binding>
```

The destination remains local. A changed source, selection, destination, or
conflict state invalidates the preview.

## Read local usage aggregates

```bash
lico agent-usage scan --agent <agent-id> --history-days 30
lico agent-usage report --agent <agent-id> --limit 10
```

Reports contain aggregates and attribution quality, not prompts, replies,
accounts, native identifiers, or local paths.
