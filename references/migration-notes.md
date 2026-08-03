# Migration Notes

## Contents

1. Export layout
2. Thread selection
3. Visibility behavior
4. Cross-platform paths
5. Extraction failures
6. Verification queries

## Export layout

A useful Codex local export normally contains:

```text
session_index.jsonl
sessions/YYYY/MM/DD/rollout-*.jsonl
archived_sessions/rollout-*.jsonl
databases/state_*.sqlite
```

An optional app database such as `codex-dev.db` is a cache/catalog, not the authoritative conversation body. Rollout JSONL files and the state database are the important sources.

Exclude credentials and machine-specific identity files such as `auth.json`, secrets, installation IDs, and source `config.toml`.

## Thread selection

For visible main-task copies, start with:

```sql
SELECT id
FROM threads
WHERE archived = 0
  AND thread_source = 'user'
  AND preview <> ''
ORDER BY created_at;
```

Inspect grouped values before relying on this query:

```sql
SELECT source, thread_source, archived, COUNT(*)
FROM threads
GROUP BY source, thread_source, archived;
```

Exclude `subagent`, guardian, and `composer_link` rows unless the user explicitly needs them. Handle archived tasks separately.

## Visibility behavior

Imported rollouts and `threads` rows can be readable by ID while absent from the desktop recent-task list. Populating `local_thread_catalog` or `session_index.jsonl` may still not make them visible in a newer app build.

The reliable fallback observed across local migrations is:

1. read one imported ID with the app thread reader;
2. create one same-directory fork;
3. confirm the new child appears in the app list;
4. obtain approval, then fork remaining top-level user tasks in bounded batches.

Do not use `[projects.'path']` in `config.toml` for visibility. It changes project trust, which can expand execution permissions, but does not register history.

## Cross-platform paths

Database `cwd` and rollout `session_meta.cwd` can disagree after path rewriting. A fork may use the original rollout path. Inspect the first child task before bulk forking and restore workspaces to the child's actual root.

Typical mapping:

```text
/Users/name/.codex                      -> C:\Users\name\.codex
/Users/name/Documents/Codex             -> C:\Users\name\Documents\Codex
```

Avoid hardcoding usernames. Pass both prefixes explicitly.

## Extraction failures

macOS archives can contain AppleDouble files, `.DS_Store`, and absolute symlinks such as `Applications -> /Applications`. Windows archive tools may return exit code 1 even after restoring every regular file.

Compare archive regular-file members with extracted regular files. Treat an unsupported Mac-only symlink as non-material only after confirming no regular files are missing.

## Verification queries

Count imported IDs present in the destination:

```sql
ATTACH DATABASE 'source-state.sqlite' AS imported;
SELECT COUNT(*)
FROM main.threads
WHERE id IN (SELECT id FROM imported.threads);
```

Check visibility candidates:

```sql
SELECT COUNT(*)
FROM threads
WHERE archived = 0
  AND thread_source = 'user'
  AND preview <> '';
```

Always verify through the current app's list/read capabilities after database checks.
