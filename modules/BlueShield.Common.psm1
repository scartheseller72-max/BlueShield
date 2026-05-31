#requires -Version 5.1
<#
    BlueShield.Common.psm1
    Shared utilities: privilege handling, console UI, prompts and helpers.
    Part of the BlueShield BSOD Diagnostic & Recovery Toolkit.
#>

$script:BSVersion = '1.1.0'

function Get-BSVersion { return $script:BSVersion }

# --------------------------------------------------------------------------
#  Privilege handling
# --------------------------------------------------------------------------
function Test-BSAdmin {
    <# Returns $true if the current session is elevated (Administrator). #>
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($id)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Assert-BSAdmin {
    <#
        Ensures the script runs elevated. If not, relaunches itself with RunAs
        and returns $false so the caller can exit the non-elevated instance.
    #>
    param([string]$ScriptPath)
    if (Test-BSAdmin) { return $true }
    Write-Warning 'Administrator rights are required. Attempting to relaunch elevated...'
    try {
        if ($ScriptPath) {
            $argList = @('-NoProfile','-ExecutionPolicy','Bypass','-File', ('"{0}"' -f $ScriptPath))
        } else {
            $argList = @('-NoProfile','-ExecutionPolicy','Bypass')
        }
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList | Out-Null
    } catch {
        Write-Warning "Elevation was cancelled or failed: $($_.Exception.Message)"
    }
    return $false
}

# --------------------------------------------------------------------------
#  Console UI
# --------------------------------------------------------------------------
function Write-BSBanner {
    $art = @'
   ____  _             ____  _     _      _     _
  | __ )| |_   _  ___ / ___|| |__ (_) ___| | __| |
  |  _ \| | | | |/ _ \\___ \| '_ \| |/ _ \ |/ _` |
  | |_) | | |_| |  __/ ___) | | | | |  __/ | (_| |
  |____/|_|\__,_|\___||____/|_| |_|_|\___|_|\__,_|
'@
    Write-Host ''
    Write-Host $art -ForegroundColor Cyan
    Write-Host ('  Windows 10 / 11 BSOD Diagnostic & Recovery Toolkit   v{0}' -f $script:BSVersion) -ForegroundColor White
    Write-Host '  ---------------------------------------------------------' -ForegroundColor DarkGray
    if (Test-BSAdmin) {
        Write-Host '  Privilege: Administrator (elevated)' -ForegroundColor Green
    } else {
        Write-Host '  Privilege: Standard user (some checks will be limited)' -ForegroundColor Yellow
    }
    Write-Host ''
}

function Write-BSSection {
    param([Parameter(Mandatory)][string]$Title)
    $bar = ('=' * 62)
    Write-Host ''
    Write-Host "  $bar" -ForegroundColor DarkCyan
    Write-Host "   $Title" -ForegroundColor Cyan
    Write-Host "  $bar" -ForegroundColor DarkCyan
}

function Write-BSItem {
    param(
        [string]$Label,
        [string]$Value,
        [System.ConsoleColor]$ValueColor = [System.ConsoleColor]::Gray
    )
    $padded = ($Label).PadRight(26)
    Write-Host ("   {0}: " -f $padded) -ForegroundColor Gray -NoNewline
    Write-Host $Value -ForegroundColor $ValueColor
}

function Write-BSStatus {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('OK','WARN','FAIL','INFO','STEP')][string]$State = 'INFO'
    )
    switch ($State) {
        'OK'   { $tag = '[ OK ]'; $color = 'Green'  }
        'WARN' { $tag = '[WARN]'; $color = 'Yellow' }
        'FAIL' { $tag = '[FAIL]'; $color = 'Red'    }
        'STEP' { $tag = '[>>>>]'; $color = 'Cyan'   }
        default{ $tag = '[INFO]'; $color = 'Gray'   }
    }
    Write-Host "   $tag " -ForegroundColor $color -NoNewline
    Write-Host $Message -ForegroundColor Gray
}

function Read-BSConfirm {
    param(
        [string]$Prompt = 'Proceed?',
        [switch]$DefaultYes
    )
    $suffix = if ($DefaultYes) { '[Y/n]' } else { '[y/N]' }
    $answer = Read-Host "   $Prompt $suffix"
    if ([string]::IsNullOrWhiteSpace($answer)) { return [bool]$DefaultYes }
    return ($answer -match '^(y|yes)$')
}

function Read-BSChoice {
    <# Prompts for a menu choice and returns the trimmed string. #>
    param([string]$Prompt = 'Select an option')
    return (Read-Host "`n   $Prompt").Trim()
}

# --------------------------------------------------------------------------
#  Reporting helpers
# --------------------------------------------------------------------------
function New-BSReportRoot {
    <# Returns (and creates) the folder where reports and logs are written. #>
    $root = Join-Path ([Environment]::GetFolderPath('Desktop')) 'BlueShield-Reports'
    if (-not (Test-Path $root)) {
        try { New-Item -ItemType Directory -Path $root -Force | Out-Null }
        catch { $root = $env:TEMP }
    }
    return $root
}

function ConvertTo-BSHtmlSafe {
    <# Minimal, dependency-free HTML encoder. #>
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    return ($Text -replace '&','&amp;' -replace '<','&lt;' -replace '>','&gt;' -replace '"','&quot;' -replace "'",'&#39;')
}

function ConvertTo-BSHtmlTable {
    <# Converts an array of PSCustomObjects to a styled HTML table fragment. #>
    param(
        [object[]]$InputObject,
        [string]$EmptyText = 'No data.'
    )
    if (-not $InputObject -or $InputObject.Count -eq 0) {
        return "<p class='muted'>$EmptyText</p>"
    }
    $cols = $InputObject[0].PSObject.Properties.Name
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<table><thead><tr>")
    foreach ($c in $cols) { [void]$sb.Append("<th>$(ConvertTo-BSHtmlSafe $c)</th>") }
    [void]$sb.Append("</tr></thead><tbody>")
    foreach ($row in $InputObject) {
        [void]$sb.Append("<tr>")
        foreach ($c in $cols) {
            $val = $row.$c
            if ($null -eq $val) { $val = '' }
            [void]$sb.Append("<td>$(ConvertTo-BSHtmlSafe ([string]$val))</td>")
        }
        [void]$sb.Append("</tr>")
    }
    [void]$sb.Append("</tbody></table>")
    return $sb.ToString()
}

# --------------------------------------------------------------------------
#  Structured logging (JSON lines)
# --------------------------------------------------------------------------
$script:BSLogFile  = $null
$script:BSLogLevel = 'Info'

function Initialize-BSLog {
    param(
        [string]$Path,
        [ValidateSet('Debug','Info','Warn','Error')][string]$Level = 'Info'
    )
    if (-not $Path) {
        $dir = Join-Path $env:ProgramData 'BlueShield\logs'
        try { if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null } } catch { $dir = $env:TEMP }
        $Path = Join-Path $dir ("BlueShield_{0:yyyyMMdd_HHmmss}.jsonl" -f (Get-Date))
    }
    $script:BSLogFile  = $Path
    $script:BSLogLevel = $Level
    return $Path
}

function Write-BSLog {
    <# Appends a structured JSON-line log entry (respects the active log level). #>
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('Debug','Info','Warn','Error')][string]$Level = 'Info',
        [string]$Component = 'General',
        [hashtable]$Data
    )
    $rank = @{ Debug = 0; Info = 1; Warn = 2; Error = 3 }
    if ($rank[$Level] -lt $rank[$script:BSLogLevel]) { return }
    $entry = [ordered]@{
        timestamp = (Get-Date).ToString('o')
        level     = $Level
        component = $Component
        message   = $Message
        machine   = $env:COMPUTERNAME
    }
    if ($Data) { foreach ($k in $Data.Keys) { $entry[$k] = $Data[$k] } }
    if ($script:BSLogFile) {
        try { Add-Content -Path $script:BSLogFile -Value ($entry | ConvertTo-Json -Compress) -Encoding UTF8 -ErrorAction SilentlyContinue } catch { }
    }
}

# --------------------------------------------------------------------------
#  Configuration
# --------------------------------------------------------------------------
function Get-BSConfig {
    <# Loads JSON config from $Path; returns built-in defaults if missing/invalid. #>
    param([string]$Path)
    if ($Path -and (Test-Path $Path)) {
        try { return (Get-Content -Raw -Path $Path -ErrorAction Stop | ConvertFrom-Json) }
        catch { Write-Warning "Failed to parse config '$Path'; using defaults. $($_.Exception.Message)" }
    }
    return ([pscustomobject][ordered]@{
        diagnostics = [ordered]@{ maxBSODEvents = 50; recentDriverDays = 30; dumpAnalysisTimeoutSeconds = 240 }
        reporting   = [ordered]@{ outputDir = 'Desktop\BlueShield-Reports'; defaultFormat = 'HTML'; autoOpen = $true }
        logging     = [ordered]@{ level = 'Info' }
        repairs     = [ordered]@{ requireConfirmation = $true }
    })
}

Export-ModuleMember -Function *-BS*, Get-BSVersion, ConvertTo-BSHtmlTable, ConvertTo-BSHtmlSafe
