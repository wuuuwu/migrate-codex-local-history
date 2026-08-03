param(
    [Parameter(Mandatory = $true)][string]$ExportRoot,
    [Parameter(Mandatory = $true)][string]$CodexHome,
    [Parameter(Mandatory = $true)][string]$OldCodexHomePrefix,
    [Parameter(Mandatory = $true)][string]$OldWorkspacePrefix,
    [Parameter(Mandatory = $true)][string]$NewWorkspacePrefix,
    [Parameter(Mandatory = $true)][string]$SafetyBackupRoot,
    [switch]$SkipProcessCheck
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Copy-MissingTree([string]$Source,[string]$Destination) {
    if (-not (Test-Path -LiteralPath $Source)) { return 0 }
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    $count = 0
    Get-ChildItem -LiteralPath $Source -Recurse -File -Force | ForEach-Object {
        $relative = $_.FullName.Substring($Source.Length).TrimStart('\')
        $target = Join-Path $Destination $relative
        if (-not (Test-Path -LiteralPath $target)) {
            New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
            Copy-Item -LiteralPath $_.FullName -Destination $target
            $count++
        }
    }
    return $count
}

if (-not $SkipProcessCheck) {
    $running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^codex($|-)' })
    if ($running.Count -gt 0) { throw 'Codex processes are running. Exit Codex and VS Code before merging.' }
}

$export = [System.IO.Path]::GetFullPath($ExportRoot)
$codexHomePath = [System.IO.Path]::GetFullPath($CodexHome)
$oldDb = Get-ChildItem -LiteralPath (Join-Path $export 'databases') -File -Filter 'state_*.sqlite' | Select-Object -First 1
$localDb = Get-ChildItem -LiteralPath $codexHomePath -File -Filter 'state_*.sqlite' | Select-Object -First 1
if (-not $oldDb -or -not $localDb) { throw 'Source or destination state database is missing.' }
$sqlite = (Get-Command sqlite3.exe -ErrorAction Stop).Source
$oldColumns = @(& $sqlite -readonly $oldDb.FullName 'pragma table_info(threads);' | ForEach-Object { ($_ -split '\|')[1] })
$localColumns = @(& $sqlite -readonly $localDb.FullName 'pragma table_info(threads);' | ForEach-Object { ($_ -split '\|')[1] })
if (($oldColumns -join '|') -ne ($localColumns -join '|')) { throw 'Thread schemas differ; do not merge with SELECT *.' }

$stamp = [DateTime]::Now.ToString('yyyyMMdd-HHmmss')
$backup = Join-Path ([System.IO.Path]::GetFullPath($SafetyBackupRoot)) "codex-before-history-merge-$stamp"
New-Item -ItemType Directory -Path $backup -Force | Out-Null
foreach ($name in @($localDb.Name,"$($localDb.Name)-wal","$($localDb.Name)-shm",'session_index.jsonl')) {
    $source = Join-Path $codexHomePath $name
    if (Test-Path -LiteralPath $source) { Copy-Item -LiteralPath $source -Destination $backup }
}
Copy-MissingTree (Join-Path $codexHomePath 'sessions') (Join-Path $backup 'sessions') | Out-Null
Copy-MissingTree (Join-Path $codexHomePath 'archived_sessions') (Join-Path $backup 'archived_sessions') | Out-Null

$ordinaryCopied = Copy-MissingTree (Join-Path $export 'sessions') (Join-Path $codexHomePath 'sessions')
$archivedCopied = Copy-MissingTree (Join-Path $export 'archived_sessions') (Join-Path $codexHomePath 'archived_sessions')

$oldDbSql = $oldDb.FullName.Replace('\','/').Replace("'","''")
$localDbSql = $localDb.FullName.Replace('\','/')
$oldHomeSql = $OldCodexHomePrefix.Replace("'","''")
$newHomeSql = $codexHomePath.Replace("'","''")
$oldWorkspaceSql = $OldWorkspacePrefix.Replace("'","''")
$newWorkspaceSql = $NewWorkspacePrefix.Replace("'","''")
$sql = @"
PRAGMA busy_timeout=10000;
ATTACH DATABASE '$oldDbSql' AS imported;
BEGIN IMMEDIATE;
INSERT OR IGNORE INTO main.threads SELECT * FROM imported.threads;
UPDATE main.threads
SET rollout_path=replace(replace(rollout_path,'$oldHomeSql','$newHomeSql'),'/',char(92)),
    cwd=replace(replace(cwd,'$oldWorkspaceSql','$newWorkspaceSql'),'/',char(92))
WHERE id IN (SELECT id FROM imported.threads);
COMMIT;
DETACH DATABASE imported;
PRAGMA wal_checkpoint(TRUNCATE);
"@
$sql | & $sqlite $localDbSql | Out-Null
if ($LASTEXITCODE -ne 0) { throw "SQLite merge failed with exit code $LASTEXITCODE" }

$localIndex = Join-Path $codexHomePath 'session_index.jsonl'
$oldIndex = Join-Path $export 'session_index.jsonl'
$byId = [ordered]@{}
foreach ($path in @($localIndex,$oldIndex)) {
    if (-not (Test-Path -LiteralPath $path)) { continue }
    foreach ($line in [System.IO.File]::ReadAllLines($path,[System.Text.Encoding]::UTF8)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try { $item=$line | ConvertFrom-Json; if ($item.id) { $byId[$item.id]=$line } } catch {}
    }
}
[System.IO.File]::WriteAllLines($localIndex,[string[]]$byId.Values,$utf8NoBom)

$importedCount = & $sqlite -readonly $localDbSql "ATTACH DATABASE '$oldDbSql' AS imported; SELECT COUNT(*) FROM main.threads WHERE id IN (SELECT id FROM imported.threads);"
[pscustomobject]@{
    safety_backup = $backup
    ordinary_sessions_copied = $ordinaryCopied
    archived_sessions_copied = $archivedCopied
    merged_index_entries = $byId.Count
    imported_threads_present = [int]$importedCount
}
