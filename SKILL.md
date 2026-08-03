---
name: migrate-codex-local-history
description: Safely migrate Codex desktop/CLI local chat history, archived sessions, task visibility, and associated workspaces between computers, especially from a copied .codex export or Mac-to-Windows backup. Use when the user asks to transfer, restore, import, recover, or make visible Codex local tasks and rollout JSONL files. Do not use for importing ChatGPT account cloud conversations into the ChatGPT sidebar.
---

# Migrate Codex Local History

## Scope

Migrate local Codex rollouts and workspaces without copying credentials. Distinguish these sources first:

- Codex local export: typically contains `sessions/`, `archived_sessions/`, `session_index.jsonl`, and `state_*.sqlite`. Continue with this skill.
- ChatGPT account export: typically contains `conversations.json` or HTML. Do not claim it can be restored into the ChatGPT sidebar; use the official ChatGPT export guidance instead.

Never copy `auth.json`, API keys, credential stores, device identifiers, or the source machine's entire `config.toml`.

## Workflow

### 1. Audit before changing anything

Run `scripts/audit-export.ps1` against the copied export and destination Codex home. Record:

- ordinary, archived, and indexed task counts;
- source and destination database schema compatibility;
- forbidden credential/config files accidentally included;
- workspace archive size and available disk space;
- whether Codex or VS Code Codex processes are running.

Stop if the export is incomplete, schemas differ, paths are ambiguous, or free space is insufficient.

### 2. Preserve the destination

Before database or rollout writes:

- require Codex and VS Code Codex processes to exit;
- back up destination `state_*.sqlite`, WAL/SHM files, `session_index.jsonl`, and existing rollout directories;
- use timestamped backups outside the destination Codex home;
- merge rather than replace destination data.

Use `scripts/merge-history-store.ps1` when its expected export layout matches. Inspect it before execution and pass explicit source/destination prefixes for path rewriting.

### 3. Merge local history

Copy only missing rollout files. Merge the `threads` rows with `INSERT OR IGNORE`, then rewrite imported rows only:

- source Codex-home prefix to destination Codex home;
- source workspace prefix to the restored workspace root.

Merge `session_index.jsonl` by task ID using UTF-8 without BOM. Verify every imported source task ID exists in the destination database and every referenced rollout path resolves.

Do not assume database presence means sidebar visibility.

### 4. Restore task-list visibility

Use current app capabilities as the verification source:

1. Call the app's thread reader for one imported task ID. If it cannot read the task, repair the store before continuing.
2. Call the app's recent-task list. If imported tasks are absent, do not keep patching catalog databases blindly.
3. Do not add task paths to `config.toml`; `[projects.'path']` controls project trust and does not register task history.
4. Ask for approval to create one same-directory fork of an imported top-level task.
5. Verify the fork appears in the task list and contains completed history.
6. Before bulk work, inspect the fork's actual `cwd`; forks may recover the original rollout `session_meta.cwd`, not the rewritten database `cwd`.
7. Ask for explicit approval before bulk forking. Select only `archived=0`, `thread_source='user'`, and non-empty previews. Exclude guardian/subagent/composer rows unless requested.
8. Fork in bounded batches (normally 4-8 concurrent operations), report progress, record failures, and retry only failed source IDs.

Forking preserves completed history but creates new task IDs and new list timestamps. State this clearly before bulk execution.

### 5. Restore workspaces

Restore files to the paths actually used by the forked tasks. Prefer a missing-only merge that preserves destination files. Use `scripts/merge-workspaces-missing.ps1` on Windows.

For Mac-to-Windows archives, treat a failed `/Applications` symlink as expected when all regular files were restored. Verify regular-file counts rather than trusting a nonzero archive-tool exit code alone.

Read `references/migration-notes.md` when paths cross operating systems, tasks remain invisible, or extraction reports partial failure.

### 6. Verify and hand off

Verify all of the following:

- imported source IDs are readable;
- expected fork count equals successful visible-copy count;
- recent-task results contain representative old titles and previews;
- a sample fork contains multiple historical turns;
- workspace paths exist and file counts are plausible;
- no existing destination files were overwritten;
- backups and logs are retained.

Do not delete the original export or safety backups automatically.

## Safety rules

- Treat database edits, trust changes, and bulk forks as separate operations.
- Require explicit approval for trust changes and bulk forks.
- Never edit a live SQLite store while Codex processes are running.
- Never use `config.toml` as a task registry.
- Prefer reversible tests with one task before bulk operations.
- If filesystem approval is unavailable, generate a reviewed launcher for the user rather than bypassing the sandbox.

## Resources

- `scripts/audit-export.ps1`: read-only export and destination audit.
- `scripts/merge-history-store.ps1`: guarded rollout/index/database merge.
- `scripts/merge-workspaces-missing.ps1`: non-overwriting Windows workspace merge.
- `references/migration-notes.md`: schemas, selection rules, and failure patterns.
