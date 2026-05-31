#requires -Version 5.1
<#
.SYNOPSIS
    BlueShield - Windows 10 / 11 BSOD Diagnostic & Recovery Toolkit.

.DESCRIPTION
    An interactive, administrator-grade toolkit to investigate and remediate
    Windows stop errors (Blue Screen of Death). Capabilities:
      * System snapshot and crash history (bugcheck decoding from the event log)
      * Crash-dump analysis via the Windows debugger (!analyze -v)
      * System file and component-store repair (SFC / DISM)
      * Storage health (SMART) and online/offline disk checks (CHKDSK)
      * Memory diagnostics (Windows Memory Diagnostic)
      * Driver health, recent-change correlation and Driver Verifier control
      * Guided, reversible automatic repairs
      * Self-contained HTML health report

.PARAMETER Mode
    Menu (default), Quick, or Full. Quick runs a fast read-only scan; Full runs
    the complete read-only diagnostic and writes an HTML report.

.PARAMETER NoElevate
    Do not attempt to relaunch elevated (some checks will be limited).

.PARAMETER OutputFormat
    Report format for -Mode Full and the export menu: HTML (default), JSON, CSV or All.

.PARAMETER OutputPath
    Base output path (without extension) for generated reports.

.PARAMETER ConfigPath
    Path to a JSON config file. Defaults to data\BlueShield.config.json.

.PARAMETER LogLevel
    Structured log verbosity: Debug, Info (default), Warn or Error.

.PARAMETER NoReport
    Run -Mode Full without writing a report.

.EXAMPLE
    .\BlueShield.ps1

.EXAMPLE
    .\BlueShield.ps1 -Mode Full

.NOTES
    Run as Administrator for full functionality.
    License: MIT.  This tool only reads diagnostic data and runs built-in
    Windows repair utilities; no third-party binaries are bundled.
#>
[CmdletBinding()]
param(
    [ValidateSet('Menu','Quick','Full')][string]$Mode = 'Menu',
    [switch]$NoElevate,
    [ValidateSet('HTML','JSON','CSV','All')][string]$OutputFormat = 'HTML',
    [string]$OutputPath,
    [string]$ConfigPath,
    [ValidateSet('Debug','Info','Warn','Error')][string]$LogLevel = 'Info',
    [switch]$NoReport
)

$ErrorActionPreference = 'Stop'
$ScriptRoot  = Split-Path -Parent $MyInvocation.MyCommand.Path
$ModuleDir   = Join-Path $ScriptRoot 'modules'
$DataPath    = Join-Path $ScriptRoot 'data\BugCheckCodes.json'

# ---- Import modules -------------------------------------------------------
try {
    Get-ChildItem -Path $ModuleDir -Filter '*.psm1' -ErrorAction Stop |
        ForEach-Object { Import-Module $_.FullName -Force -DisableNameChecking }
} catch {
    Write-Host "Failed to import BlueShield modules from '$ModuleDir': $($_.Exception.Message)" -ForegroundColor Red
    return
}

# ---- Elevation ------------------------------------------------------------
if (-not $NoElevate -and -not (Test-BSAdmin)) {
    if (-not (Assert-BSAdmin -ScriptPath $MyInvocation.MyCommand.Path)) { return }
    return
}

# ---- Logging (transcript) -------------------------------------------------
$LogDir = Join-Path $env:ProgramData 'BlueShield\logs'
try { if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null } } catch { $LogDir = $env:TEMP }
$Transcript = Join-Path $LogDir ("BlueShield_{0:yyyyMMdd_HHmmss}.log" -f (Get-Date))
try { Start-Transcript -Path $Transcript -ErrorAction SilentlyContinue | Out-Null } catch { }

$Catalog = Get-BSBugCheckCatalog -DataPath $DataPath

# ---- Configuration & structured logging -----------------------------------
if (-not $ConfigPath) { $ConfigPath = Join-Path $ScriptRoot 'data\BlueShield.config.json' }
$Config = Get-BSConfig -Path $ConfigPath
if (-not $PSBoundParameters.ContainsKey('LogLevel') -and $Config -and $Config.logging -and ($Config.logging.level -in @('Debug','Info','Warn','Error'))) {
    $LogLevel = [string]$Config.logging.level
}
Initialize-BSLog -Level $LogLevel | Out-Null
Write-BSLog -Message 'BlueShield session started' -Component 'Main' -Data @{ mode = $Mode; outputFormat = $OutputFormat }

# --------------------------------------------------------------------------
#  Small helpers (UI flow)
# --------------------------------------------------------------------------
function Wait-BSKey { Read-Host "`n   Press Enter to return to the menu" | Out-Null }

function Show-BSBugCheckDecoded {
    param($Code, $Params)
    if (-not $Code) { return }
    $r = Resolve-BSBugCheck -Code $Code -Catalog $Catalog
    Write-Host ''
    Write-BSItem 'Stop code' ("{0}  {1}" -f $r.Code, $r.Name) ([System.ConsoleColor]::White)
    if ($Params) { Write-BSItem 'Parameters' $Params }
    Write-Host ("   {0}" -f $r.Description) -ForegroundColor Gray
    if ($r.Causes -and $r.Causes.Count) {
        Write-Host '   Likely causes:' -ForegroundColor DarkCyan
        $r.Causes | ForEach-Object { Write-Host "     - $_" -ForegroundColor Gray }
    }
    if ($r.Fixes -and $r.Fixes.Count) {
        Write-Host '   Recommended fixes:' -ForegroundColor DarkCyan
        $r.Fixes | ForEach-Object { Write-Host "     - $_" -ForegroundColor Gray }
    }
}

# --------------------------------------------------------------------------
#  Orchestrators
# --------------------------------------------------------------------------
function Invoke-BSQuickScan {
    Write-BSSection 'System Snapshot'
    $snap = Get-BSSystemSnapshot
    Write-BSItem 'Computer'      $snap.ComputerName
    Write-BSItem 'OS'            ("{0} (Build {1}) {2}" -f $snap.OS, $snap.Build, $snap.Architecture)
    Write-BSItem 'Manufacturer'  ("{0} {1}" -f $snap.Manufacturer, $snap.Model)
    Write-BSItem 'CPU'           $snap.CPU
    Write-BSItem 'RAM (GB)'      ([string]$snap.RAM_GB)
    Write-BSItem 'Last boot'     ([string]$snap.LastBoot)
    Write-BSItem 'Uptime (hrs)'  ([string]$snap.UptimeHours)
    Write-BSItem 'BIOS'          ("{0}  ({1})" -f $snap.BIOS, $snap.BIOSDate)

    Write-BSSection 'Recent BSOD History (event log)'
    $hist = Get-BSBSODHistory -MaxEvents 25
    if (-not $hist -or $hist.Count -eq 0) {
        Write-BSStatus 'No bugcheck (1001) events found. That is a good sign.' 'OK'
    } else {
        Write-BSStatus ("{0} bugcheck event(s) found. Most recent first:" -f $hist.Count) 'WARN'
        $hist | Select-Object -First 8 | Format-Table Time, BugCheck, Parameters, DumpFile -AutoSize | Out-Host
        $latest = $hist | Select-Object -First 1
        if ($latest.BugCheck) {
            Write-Host '   --- Decoding most recent stop code ---' -ForegroundColor DarkCyan
            Show-BSBugCheckDecoded -Code $latest.BugCheck -Params $latest.Parameters
        }
    }

    Write-BSSection 'Crash Dump Files'
    $dumps = Get-BSDumpFiles
    if (-not $dumps -or $dumps.Count -eq 0) { Write-BSStatus 'No dump files present.' 'INFO' }
    else { $dumps | Format-Table Type, SizeMB, Modified, Path -AutoSize | Out-Host }

    Write-BSSection 'Problem Devices & Recent Drivers'
    $probs = Get-BSProblemDevices
    if (-not $probs -or @($probs).Count -eq 0) { Write-BSStatus 'No devices reporting errors.' 'OK' }
    else { Write-BSStatus ("{0} device(s) with a non-OK status:" -f @($probs).Count) 'WARN'; $probs | Format-Table Status, Class, FriendlyName -AutoSize | Out-Host }
    $recent = Get-BSRecentDrivers -Days 30
    if ($recent -and @($recent).Count) {
        Write-Host '   Drivers changed in the last 30 days (correlate with crash onset):' -ForegroundColor DarkCyan
        $recent | Select-Object -First 12 | Format-Table Name, LastWriteTime, SizeKB -AutoSize | Out-Host
    }
    return $snap
}

function Get-BSReportData {
    <# Collects all diagnostic data into an ordered dictionary for reporting/export. #>
    $snap = Get-BSSystemSnapshot
    $hist = Get-BSBSODHistory -MaxEvents 50
    $data = [ordered]@{}
    $data['System Snapshot']          = @($snap | Select-Object ComputerName,OS,Build,Architecture,CPU,Cores,RAM_GB,LastBoot,UptimeHours,Manufacturer,Model,BIOS)
    $data['BSOD History']             = @($hist)
    $data['Unexpected Shutdowns']     = @(Get-BSUnexpectedShutdowns -MaxEvents 15)
    $data['Crash Dump Files']         = @(Get-BSDumpFiles)
    if ($hist -and @($hist).Count -and ($hist | Select-Object -First 1).BugCheck) {
        $data['Most Recent Stop Code'] = (Format-BSBugCheckHtml -Resolved (Resolve-BSBugCheck -Code (($hist | Select-Object -First 1).BugCheck) -Catalog $Catalog))
    }
    $data['Security Posture']         = @(Get-BSSecurityPosture)
    $data['Storage Health']           = @(Get-BSStorageHealth)
    $data['Volumes']                  = @(Get-BSVolumeStatus)
    $data['Memory Modules']           = @(Get-BSMemoryModules)
    $data['Problem Devices']          = @(Get-BSProblemDevices)
    $data['Recently Changed Drivers'] = @(Get-BSRecentDrivers -Days 30)
    $data['Risky Drivers']            = @(Get-BSDriverRiskScore -Top 25)
    $data['Third-Party Drivers']      = @(Get-BSThirdPartyDrivers -Top 20)
    $data['Recent Windows Updates']   = @(Get-BSRecentUpdates -Count 15)
    return @{ Data = $data; Snapshot = $snap }
}

function Invoke-BSFullDiagnostic {
    $snap = Invoke-BSQuickScan

    Write-BSSection 'Storage Health (SMART)'
    $storage = Get-BSStorageHealth
    if ($storage -and @($storage).Count) { $storage | Format-Table -AutoSize | Out-Host }
    else { Write-BSStatus 'Storage reliability data unavailable.' 'INFO' }
    $vols = Get-BSVolumeStatus
    if ($vols) { $vols | Format-Table -AutoSize | Out-Host }

    Write-BSSection 'Memory Modules & Last Diagnostic'
    $mem = Get-BSMemoryModules
    if ($mem -and @($mem).Count) { $mem | Format-Table -AutoSize | Out-Host }
    $memRes = Get-BSMemoryDiagnosticResults
    if ($memRes -and @($memRes).Count) { $memRes | Format-Table Time, Result -AutoSize | Out-Host }
    else { Write-BSStatus 'No prior Windows Memory Diagnostic results found.' 'INFO' }

    Write-BSSection 'Third-Party Drivers (recent first)'
    $third = Get-BSThirdPartyDrivers -Top 20
    if ($third -and @($third).Count) { $third | Format-Table -AutoSize | Out-Host }

    Write-BSSection 'Recent Windows Updates'
    $updates = Get-BSRecentUpdates -Count 12
    if ($updates -and @($updates).Count) { $updates | Format-Table -AutoSize | Out-Host }

    # ---- Build & export report ----
    if ($NoReport) {
        Write-BSSection 'Report'
        Write-BSStatus 'Report generation skipped (-NoReport).' 'INFO'
        return $null
    }
    $rd = Get-BSReportData
    Write-BSSection 'Report'
    $paths = Export-BSReport -Data $rd.Data -Snapshot $rd.Snapshot -Format $OutputFormat -OutputPath $OutputPath
    foreach ($p in @($paths)) { Write-BSStatus ("Report written: {0}" -f $p) 'OK' }
    $htmlPath = @($paths) | Where-Object { $_ -like '*.html' } | Select-Object -First 1
    if ($htmlPath) { try { Start-Process $htmlPath | Out-Null } catch { } }
    Write-BSLog -Message 'Full diagnostic complete' -Component 'Report' -Data @{ format = $OutputFormat; files = (@($paths).Count) }
    return $paths
}

function Invoke-BSAnalyzeDumpsMenu {
    Write-BSSection 'Crash Dump Analysis'
    $dumps = Get-BSDumpFiles
    if (-not $dumps -or @($dumps).Count -eq 0) {
        Write-BSStatus 'No dump files found in C:\Windows\Minidump or C:\Windows\MEMORY.DMP.' 'INFO'
        Write-Host '   Tip: ensure crash dumps are enabled (System > Advanced > Startup and Recovery).' -ForegroundColor DarkCyan
        return
    }
    $i = 1
    $indexed = @($dumps | ForEach-Object { [PSCustomObject]@{ '#'=$i; Type=$_.Type; SizeMB=$_.SizeMB; Modified=$_.Modified; Path=$_.Path }; $i++ })
    $indexed | Format-Table '#', Type, SizeMB, Modified, Path -AutoSize | Out-Host

    $dbg = Find-BSDebugger
    if (-not $dbg) {
        Write-BSStatus 'Windows debugger not installed - showing header-level bugcheck only.' 'WARN'
        Write-Host (Get-BSDebuggerInstallHint) -ForegroundColor DarkGray
    } else {
        Write-BSStatus ("Debugger found: {0}" -f $dbg) 'OK'
    }

    $sel = Read-BSChoice 'Enter dump number to analyze (or blank to cancel)'
    if ([string]::IsNullOrWhiteSpace($sel)) { return }
    $idx = 0
    if (-not [int]::TryParse($sel, [ref]$idx) -or $idx -lt 1 -or $idx -gt $indexed.Count) {
        Write-BSStatus 'Invalid selection.' 'FAIL'; return
    }
    $target = $indexed[$idx - 1].Path

    # Header-level read first (works without a debugger)
    $hdr = Read-BSDumpHeader -Path $target
    if ($hdr -and $hdr.BugCheck) {
        Write-Host ''
        Write-BSStatus ("Header bugcheck: {0}  (params {1}, {2}, {3}, {4})" -f $hdr.BugCheck,$hdr.Param1,$hdr.Param2,$hdr.Param3,$hdr.Param4) 'INFO'
        Show-BSBugCheckDecoded -Code $hdr.BugCheck
    }

    if ($dbg) {
        Write-BSStatus 'Running !analyze -v (symbols may download on first run; please wait)...' 'STEP'
        $res = Invoke-BSDumpAnalysis -DumpPath $target -Debugger $dbg
        if ($res.Analyzed) {
            Write-Host ''
            Write-BSItem 'Bug check'      ([string]$res.BugCheckCode) ([System.ConsoleColor]::White)
            Write-BSItem 'Faulting image' ([string]$res.ImageName)
            Write-BSItem 'Module'         ([string]$res.ModuleName)
            Write-BSItem 'Process'        ([string]$res.ProcessName)
            Write-BSItem 'Failure bucket' ([string]$res.FailureBucket)
            Write-BSItem 'Full log'       $res.LogFile
            if ($res.BugCheckCode) { Show-BSBugCheckDecoded -Code $res.BugCheckCode }
            if (Read-BSConfirm 'Open the full analysis log now?') { try { Start-Process notepad.exe $res.LogFile } catch { } }
        } else {
            Write-BSStatus 'Analysis did not produce output.' 'WARN'
            if ($res.Hint) { Write-Host $res.Hint -ForegroundColor DarkGray }
        }
    }
}

function Invoke-BSRepairsMenu {
    while ($true) {
        Write-BSSection 'Guided Repairs'
        Write-Host '    1. Repair system files            (sfc /scannow)'        -ForegroundColor Gray
        Write-Host '    2. Repair component store         (DISM /RestoreHealth)' -ForegroundColor Gray
        Write-Host '    3. Online disk scan               (chkdsk /scan)'        -ForegroundColor Gray
        Write-Host '    4. Schedule full disk repair      (chkdsk /f /r @ boot)' -ForegroundColor Gray
        Write-Host '    5. Disable Fast Startup'                                  -ForegroundColor Gray
        Write-Host '    6. Reset Windows Update components'                       -ForegroundColor Gray
        Write-Host '    7. Reset power plan to Balanced'                          -ForegroundColor Gray
        Write-Host '    8. Clear temporary files'                                 -ForegroundColor Gray
        Write-Host '    9. Run SFC + DISM together (recommended sequence)'        -ForegroundColor Gray
        Write-Host '    0. Back'                                                  -ForegroundColor DarkGray
        $c = Read-BSChoice 'Repair option'
        switch ($c) {
            '1' { Invoke-BSSfcScan | Format-List | Out-Host; Wait-BSKey }
            '2' { Invoke-BSDism -Operation RestoreHealth | Format-List | Out-Host; Wait-BSKey }
            '3' { Invoke-BSDiskScan | Format-List | Out-Host; Wait-BSKey }
            '4' { if (Read-BSConfirm 'Schedule full chkdsk /f /r at next reboot?') { Request-BSDiskRepair | Format-List | Out-Host }; Wait-BSKey }
            '5' { Disable-BSFastStartup | Format-List | Out-Host; Wait-BSKey }
            '6' { if (Read-BSConfirm 'Reset Windows Update components?') { Reset-BSWindowsUpdate | Format-List | Out-Host }; Wait-BSKey }
            '7' { Restore-BSPowerPlan | Format-List | Out-Host; Wait-BSKey }
            '8' { Clear-BSTempFiles | Format-List | Out-Host; Wait-BSKey }
            '9' {
                Write-BSStatus 'Running DISM /RestoreHealth then SFC /scannow...' 'STEP'
                Invoke-BSDism -Operation RestoreHealth | Format-List | Out-Host
                Invoke-BSSfcScan | Format-List | Out-Host
                Wait-BSKey
            }
            '0' { return }
            default { Write-BSStatus 'Unknown option.' 'WARN' }
        }
    }
}

function Invoke-BSVerifierMenu {
    Write-BSSection 'Driver Verifier (ADVANCED)'
    Write-Host '   Driver Verifier stress-tests drivers to force the culprit to crash with' -ForegroundColor Gray
    Write-Host '   a clear DRIVER_VERIFIER_DETECTED_VIOLATION (0xC4) naming the bad .sys.'   -ForegroundColor Gray
    Write-Host '   WARNING: it can cause boot loops. Recovery: Safe Mode > verifier /reset.' -ForegroundColor Yellow
    Write-Host ''
    Write-Host '    1. Show current settings   (verifier /querysettings)' -ForegroundColor Gray
    Write-Host '    2. Enable on a list of drivers (you type the .sys names)' -ForegroundColor Gray
    Write-Host '    3. Enable on ALL drivers (most aggressive)' -ForegroundColor Gray
    Write-Host '    4. Reset / disable Driver Verifier' -ForegroundColor Gray
    Write-Host '    0. Back' -ForegroundColor DarkGray
    $c = Read-BSChoice 'Verifier option'
    switch ($c) {
        '1' { Invoke-BSDriverVerifier -Action Query | Out-Null; Wait-BSKey }
        '2' {
            $list = Read-BSChoice 'Enter .sys names separated by spaces (e.g. nvlddmkm.sys rtwlanu.sys)'
            $drivers = $list -split '\s+' | Where-Object { $_ }
            if ($drivers.Count -and (Read-BSConfirm ("Enable verification on: {0} ? A reboot is required." -f ($drivers -join ', ')))) {
                Invoke-BSDriverVerifier -Action EnableList -Drivers $drivers | Out-Null
            }
            Wait-BSKey
        }
        '3' { if (Read-BSConfirm 'Enable Driver Verifier on ALL drivers? Ensure you can reach Safe Mode first.') { Invoke-BSDriverVerifier -Action EnableAll | Out-Null }; Wait-BSKey }
        '4' { Invoke-BSDriverVerifier -Action Reset | Out-Null; Wait-BSKey }
        '0' { return }
        default { Write-BSStatus 'Unknown option.' 'WARN' }
    }
}

function Invoke-BSLookupMenu {
    Write-BSSection 'Bugcheck Code Lookup'
    $code = Read-BSChoice 'Enter a stop code (e.g. 0x00000133, 133, or DPC_WATCHDOG_VIOLATION search by code)'
    if ([string]::IsNullOrWhiteSpace($code)) { return }
    Show-BSBugCheckDecoded -Code $code
    Wait-BSKey
}

# --------------------------------------------------------------------------
#  Main
# --------------------------------------------------------------------------
function Show-BSMenu {
    Write-Host ''
    Write-Host '   +--------------------------------------------------------------+' -ForegroundColor DarkCyan
    Write-Host '   |                     BLUESHIELD  MENU                         |' -ForegroundColor Cyan
    Write-Host '   +--------------------------------------------------------------+' -ForegroundColor DarkCyan
    Write-Host '     1. Quick scan            (snapshot + BSOD history + dumps)'  -ForegroundColor Gray
    Write-Host '     2. Full diagnostic       (everything + HTML report)'         -ForegroundColor Gray
    Write-Host '     3. Analyze crash dumps   (WinDbg !analyze -v)'               -ForegroundColor Gray
    Write-Host '     4. BSOD history & decode (event log)'                        -ForegroundColor Gray
    Write-Host '     5. Storage & disk health (SMART / chkdsk)'                   -ForegroundColor Gray
    Write-Host '     6. Memory diagnostic     (schedule mdsched)'                 -ForegroundColor Gray
    Write-Host '     7. Driver health & recent changes'                          -ForegroundColor Gray
    Write-Host '     8. Driver Verifier       (advanced)'                         -ForegroundColor Gray
    Write-Host '     9. Guided repairs        (SFC / DISM / chkdsk / fixes)'      -ForegroundColor Gray
    Write-Host '    10. Generate HTML report'                                     -ForegroundColor Gray
    Write-Host '    11. Look up a bugcheck code'                                  -ForegroundColor Gray
    Write-Host '    12. Security posture & risky drivers'                         -ForegroundColor Gray
    Write-Host '    13. Export full report   (HTML / JSON / CSV)'                  -ForegroundColor Gray
    Write-Host '     0. Exit'                                                     -ForegroundColor DarkGray
}

Clear-Host
Write-BSBanner

switch ($Mode) {
    'Quick' { Invoke-BSQuickScan | Out-Null; if ($Transcript) { try { Stop-Transcript | Out-Null } catch { } }; return }
    'Full'  { Invoke-BSFullDiagnostic | Out-Null; if ($Transcript) { try { Stop-Transcript | Out-Null } catch { } }; return }
}

$run = $true
while ($run) {
    Show-BSMenu
    $choice = Read-BSChoice 'Select an option'
    try {
        switch ($choice) {
            '1'  { Invoke-BSQuickScan | Out-Null; Wait-BSKey }
            '2'  { Invoke-BSFullDiagnostic | Out-Null; Wait-BSKey }
            '3'  { Invoke-BSAnalyzeDumpsMenu; Wait-BSKey }
            '4'  {
                Write-BSSection 'BSOD History & Decode'
                $h = Get-BSBSODHistory -MaxEvents 50
                if (-not $h -or @($h).Count -eq 0) { Write-BSStatus 'No bugcheck events recorded.' 'OK' }
                else {
                    $h | Format-Table Time, BugCheck, Parameters, DumpFile -AutoSize | Out-Host
                    $us = Get-BSUnexpectedShutdowns
                    if ($us -and @($us).Count) { Write-Host '   Unexpected shutdowns:' -ForegroundColor DarkCyan; $us | Format-Table Time, EventId, Note -AutoSize | Out-Host }
                    $last = $h | Select-Object -First 1
                    if ($last.BugCheck) { Write-Host '   --- Most recent stop code ---' -ForegroundColor DarkCyan; Show-BSBugCheckDecoded -Code $last.BugCheck -Params $last.Parameters }
                }
                Wait-BSKey
            }
            '5'  {
                Write-BSSection 'Storage & Disk Health'
                Get-BSStorageHealth | Format-Table -AutoSize | Out-Host
                Get-BSVolumeStatus  | Format-Table -AutoSize | Out-Host
                if (Read-BSConfirm 'Run an online disk scan (chkdsk /scan) on the system drive now?') { Invoke-BSDiskScan | Format-List | Out-Host }
                Wait-BSKey
            }
            '6'  { Start-BSMemoryDiagnostic | Format-List | Out-Host; Wait-BSKey }
            '7'  {
                Write-BSSection 'Driver Health & Recent Changes'
                $p = Get-BSProblemDevices
                if ($p -and @($p).Count) { $p | Format-Table Status, Class, FriendlyName -AutoSize | Out-Host } else { Write-BSStatus 'No problem devices.' 'OK' }
                Write-Host '   Recently changed drivers (30d):' -ForegroundColor DarkCyan
                Get-BSRecentDrivers -Days 30 | Format-Table Name, LastWriteTime, SizeKB -AutoSize | Out-Host
                Write-Host '   Third-party drivers:' -ForegroundColor DarkCyan
                Get-BSThirdPartyDrivers -Top 20 | Format-Table -AutoSize | Out-Host
                Wait-BSKey
            }
            '8'  { Invoke-BSVerifierMenu }
            '9'  { Invoke-BSRepairsMenu }
            '10' { Invoke-BSFullDiagnostic | Out-Null; Wait-BSKey }
            '11' { Invoke-BSLookupMenu }
            '12' {
                Write-BSSection 'Security Posture & Risky Drivers'
                Get-BSSecurityPosture | Format-List | Out-Host
                Write-Host '   Risky / unsigned / outdated drivers (top 25):' -ForegroundColor DarkCyan
                $rk = Get-BSDriverRiskScore -Top 25
                if ($rk -and @($rk).Count) { $rk | Format-Table -AutoSize | Out-Host }
                else { Write-BSStatus 'No elevated-risk drivers detected.' 'OK' }
                Wait-BSKey
            }
            '13' {
                Write-BSSection 'Export Full Report'
                $fmt = Read-BSChoice 'Format - HTML / JSON / CSV / All (default HTML)'
                if ([string]::IsNullOrWhiteSpace($fmt)) { $fmt = 'HTML' }
                $fmt = $fmt.Trim().ToUpper()
                if ($fmt -eq 'ALL') { $fmt = 'All' }
                if ($fmt -notin @('HTML','JSON','CSV','All')) { Write-BSStatus 'Unknown format; using HTML.' 'WARN'; $fmt = 'HTML' }
                Write-BSStatus 'Collecting data (includes a driver risk scan; please wait)...' 'STEP'
                $rd = Get-BSReportData
                $paths = Export-BSReport -Data $rd.Data -Snapshot $rd.Snapshot -Format $fmt
                foreach ($p in @($paths)) { Write-BSStatus ("Written: {0}" -f $p) 'OK' }
                Wait-BSKey
            }
            '0'  { $run = $false }
            default { Write-BSStatus 'Unknown option. Enter a number from the menu.' 'WARN' }
        }
    } catch {
        Write-BSStatus ("Error: {0}" -f $_.Exception.Message) 'FAIL'
        Wait-BSKey
    }
}

Write-Host ''
Write-Host '   Thank you for using BlueShield. Stay stable out there.' -ForegroundColor Cyan
Write-BSLog -Message 'BlueShield session ended' -Component 'Main'
if ($Transcript) { try { Stop-Transcript | Out-Null } catch { } }
