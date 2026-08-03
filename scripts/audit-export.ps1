param(
    [Parameter(Mandatory = $true)][string]$ExportRoot,
    [Parameter(Mandatory = $true)][string]$CodexHome
)

$ErrorActionPreference = 'Stop'
$export = [System.IO.Path]::GetFullPath($ExportRoot)
$codexHomePath = [System.IO.Path]::GetFullPath($CodexHome)
$sessions = Join-Path $export 'sessions'
$archived = Join-Path $export 'archived_sessions'
$index = Join-Path $export 'session_index.jsonl'
$databases = Join-Path $export 'databases'
$state = Get-ChildItem -LiteralPath $databases -File -Filter 'state_*.sqlite' -ErrorAction SilentlyContinue | Select-Object -First 1
$destinationState = Get-ChildItem -LiteralPath $codexHomePath -File -Filter 'state_*.sqlite' -ErrorAction SilentlyContinue | Select-Object -First 1
$forbidden = Get-ChildItem -LiteralPath $export -Recurse -File -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^(auth\.json|config\.toml|installation_id|cap_sid)$' }
$processes = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^codex($|-)' })
$sqlite = Get-Command sqlite3.exe -ErrorAction SilentlyContinue

$sourceColumns = @()
$destinationColumns = @()
if ($sqlite -and $state) {
    $sourceColumns = @(& $sqlite.Source -readonly $state.FullName 'pragma table_info(threads);' | ForEach-Object { ($_ -split '\|')[1] })
}
if ($sqlite -and $destinationState) {
    $destinationColumns = @(& $sqlite.Source -readonly $destinationState.FullName 'pragma table_info(threads);' | ForEach-Object { ($_ -split '\|')[1] })
}

[pscustomobject]@{
    export_root = $export
    codex_home = $codexHomePath
    ordinary_session_files = @(Get-ChildItem -LiteralPath $sessions -Recurse -File -Filter '*.jsonl' -ErrorAction SilentlyContinue).Count
    archived_session_files = @(Get-ChildItem -LiteralPath $archived -Recurse -File -Filter '*.jsonl' -ErrorAction SilentlyContinue).Count
    session_index_lines = if (Test-Path -LiteralPath $index) { @([System.IO.File]::ReadAllLines($index)).Count } else { 0 }
    source_state_database = if ($state) { $state.FullName } else { $null }
    destination_state_database = if ($destinationState) { $destinationState.FullName } else { $null }
    thread_schema_matches = ($sourceColumns.Count -gt 0 -and (($sourceColumns -join '|') -eq ($destinationColumns -join '|')))
    forbidden_files = @($forbidden | ForEach-Object { $_.FullName })
    running_codex_processes = @($processes | ForEach-Object { [pscustomobject]@{ name=$_.ProcessName; id=$_.Id; path=$_.Path } })
    sqlite_available = [bool]$sqlite
} | ConvertTo-Json -Depth 5
