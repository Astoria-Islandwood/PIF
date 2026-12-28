<#
.SYNOPSIS
  Read-only inventory of an installed SUA / POSIX subsystem.
.DESCRIPTION
  Runs on the reference VM (PowerShell 3.0 or later). Changes nothing on the
  system except writing the JSON report named by -OutFile.
  The report deliberately leaves out user, computer and product identifiers.
  Imports and exports are analysed on the host, not here.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $OutFile,
    [string] $SuaRoot = (Join-Path $env:SystemRoot 'SUA'),
    [string] $NamePattern = '^(psx|posix|suares).*\.(exe|dll|sys)$'
)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

# A 32-bit shell on 64-bit Windows is silently redirected from System32 to SysWOW64.
$redirected = [Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess
$system32 = Join-Path $env:SystemRoot $(if ($redirected) { 'Sysnative' } else { 'System32' })

function Get-PeHeader([string] $Path) {
    # Returns $null when the file is not a PE image. A file that has a PE signature but no valid
    # optional header is reported in Errors, and is not counted as an image.
    $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]'ReadWrite,Delete'))
    try {
        $reader = New-Object IO.BinaryReader($stream)
        if ($stream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5A4D) { return $null }
        $stream.Position = 0x3C
        $pe = $reader.ReadUInt32()
        if ($pe + 4 -gt $stream.Length) { return $null }
        $stream.Position = $pe
        if ($reader.ReadUInt32() -ne 0x4550) { return $null }
        if ($pe + 26 -gt $stream.Length) {
            [void] $errors.Add("$Path has a PE signature but ends before its optional header")
            return $null
        }
        $machine = $reader.ReadUInt16()
        $stream.Position = $pe + 20
        $optionalSize = $reader.ReadUInt16()
        $stream.Position = $pe + 24
        $magic = $reader.ReadUInt16()
        # Smallest valid size: the fixed fields that come before the data directories.
        $minimumSize = switch ($magic) { 0x10B { 96 } 0x20B { 112 } default { 0 } }
        if (-not $minimumSize -or $optionalSize -lt $minimumSize -or $pe + 24 + $optionalSize -gt $stream.Length) {
            [void] $errors.Add("$Path has a PE signature but no valid optional header")
            return $null
        }
        $stream.Position = $pe + 24 + 68   # Subsystem: same offset in PE32 and PE32+
        $subsystem = $reader.ReadUInt16()
        New-Object PSObject -Property @{
            Machine = '0x{0:X4}' -f $machine; Magic = '0x{0:X3}' -f $magic; Subsystem = [int] $subsystem
        }
    } finally { $stream.Dispose() }
}

function Get-Sha256([string] $Path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]'ReadWrite,Delete'))
    try { ([BitConverter]::ToString($sha.ComputeHash($stream)) -replace '-', '').ToLowerInvariant() }
    finally { $stream.Dispose(); $sha.Dispose() }
}

function Get-RegistryValues([string] $Key) {
    $item = Get-Item -LiteralPath $Key -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $null }
    $values = @{}
    foreach ($name in $item.GetValueNames()) {
        $label = if ($name) { $name } else { '(default)' }
        $values[$label] = @{
            Kind  = $item.GetValueKind($name).ToString()
            Value = $item.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        }
    }
    $values
}

$errors = New-Object Collections.ArrayList

# --- Components in the Windows system directories
$components = foreach ($dir in $env:SystemRoot, $system32, (Join-Path $system32 'drivers'), (Join-Path $env:SystemRoot 'SysWOW64')) {
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue |
        Where-Object { -not $_.PSIsContainer -and $_.Name -match $NamePattern } | ForEach-Object {
            try {
                $v = $_.VersionInfo
                @{
                    Path = $_.FullName -replace '\\Sysnative\\', '\System32\'
                    Length = $_.Length; Sha256 = Get-Sha256 $_.FullName; Pe = Get-PeHeader $_.FullName
                    FileVersion = '{0}.{1}.{2}.{3}' -f $v.FileMajorPart, $v.FileMinorPart, $v.FileBuildPart, $v.FilePrivatePart
                    FileDescription = $v.FileDescription
                }
            } catch { [void] $errors.Add("$($_.TargetObject) $($_.Exception.Message)") }
        }
}

# --- PE images below the SUA root, grouped by machine and subsystem
$tree = $null
if (Test-Path -LiteralPath $SuaRoot) {
    $groups = @{}; $files = 0
    Get-ChildItem -LiteralPath $SuaRoot -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable +walk |
        Where-Object { -not $_.PSIsContainer } | ForEach-Object {
            $files++
            $full = $_.FullName
            try {
                $pe = Get-PeHeader $full
                if ($pe) {
                    $key = '{0}/subsystem {1}' -f $pe.Machine, $pe.Subsystem
                    if (-not $groups.ContainsKey($key)) { $groups[$key] = @{ Count = 0; Examples = @() } }
                    $groups[$key].Count++
                    if ($groups[$key].Examples.Count -lt 5) { $groups[$key].Examples += $full.Substring($SuaRoot.Length) }
                }
            } catch { [void] $errors.Add("$full $($_.Exception.Message)") }
        }
    $tree = @{ Root = $SuaRoot; Files = $files; WalkErrors = @($walk).Count; PeImages = $groups }
}

# --- Configuration, read-only
$services = @(Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services' -ErrorAction SilentlyContinue |
    Where-Object { $_.PSChildName -match '^(psx|posix|interix)' } | ForEach-Object {
        @{ Name = $_.PSChildName; Values = Get-RegistryValues $_.PSPath }
    })
try {
    $features = @(Get-WindowsOptionalFeature -Online | Where-Object { $_.FeatureName -match 'SUA|UNIX|POSIX' } |
        ForEach-Object { @{ Name = $_.FeatureName; State = $_.State.ToString() } })
} catch { $features = "unavailable: $($_.Exception.Message)" }

$nt = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$report = @{
    SchemaVersion = 1
    GeneratedUtc  = [DateTime]::UtcNow.ToString('s') + 'Z'
    Windows       = @{
        ProductName = $nt.ProductName; EditionId = $nt.EditionID; Build = $nt.CurrentBuild; BuildLab = $nt.BuildLab
        Is64Bit = [Environment]::Is64BitOperatingSystem
    }
    Shell         = @{ PowerShell = $PSVersionTable.PSVersion.ToString(); Is64Bit = [Environment]::Is64BitProcess }
    Subsystems    = Get-RegistryValues 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\SubSystems'
    Services      = $services
    Features      = $features
    Components    = @($components | Where-Object { $_ })
    SuaTree       = $tree
    Errors        = @($errors)
}
[IO.File]::WriteAllText($OutFile, ($report | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding($false)))
"components=$(@($report.Components).Count) errors=$($errors.Count) out=$OutFile"
