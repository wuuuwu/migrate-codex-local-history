param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Destination,
    [string]$LogPath
)

$ErrorActionPreference = 'Stop'
$sourcePath = [System.IO.Path]::GetFullPath($Source).TrimEnd('\')
$destinationPath = [System.IO.Path]::GetFullPath($Destination).TrimEnd('\')
if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) { throw "Source is missing: $sourcePath" }
if ($sourcePath -eq $destinationPath) { throw 'Source and destination must differ.' }
New-Item -ItemType Directory -Path $destinationPath -Force | Out-Null
if (-not $LogPath) { $LogPath = Join-Path ([System.IO.Path]::GetTempPath()) 'codex-workspace-merge.log' }

& robocopy.exe $sourcePath $destinationPath /E /XC /XN /XO /COPY:DAT /DCOPY:DAT /R:1 /W:1 /XJ /NP /TEE "/LOG+:$LogPath"
$code = $LASTEXITCODE
if ($code -ge 8) { throw "robocopy failed with exit code $code" }

[pscustomobject]@{
    source = $sourcePath
    destination = $destinationPath
    robocopy_exit_code = $code
    destination_files = @(Get-ChildItem -LiteralPath $destinationPath -Recurse -File -Force -ErrorAction SilentlyContinue).Count
    log = [System.IO.Path]::GetFullPath($LogPath)
}
