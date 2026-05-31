#requires -Version 5.1
<#
    BlueShield.Remediation.psm1
    Repair actions: SFC, DISM, CHKDSK, Windows Memory Diagnostic, Driver
    Verifier control, Fast Startup, temp cleanup and Windows Update reset.
    Every action that changes system state is guarded by the caller's prompts.
#>

# --------------------------------------------------------------------------
#  System file & image integrity
# --------------------------------------------------------------------------
function Invoke-BSSfcScan {
    [CmdletBinding()] param()
    Write-Host '   Running System File Checker (sfc /scannow). This can take several minutes...' -ForegroundColor Cyan
    $p = Start-Process -FilePath 'sfc.exe' -ArgumentList '/scannow' -NoNewWindow -Wait -PassThru
    $verdict = switch ($p.ExitCode) {
        0 { 'No integrity violations, or violations repaired.' }
        default { 'SFC reported issues. Review %WinDir%\Logs\CBS\CBS.log.' }
    }
    return [PSCustomObject]@{ Tool='sfc /scannow'; ExitCode=$p.ExitCode; Result=$verdict }
}

function Invoke-BSDism {
    [CmdletBinding()]
    param([ValidateSet('CheckHealth','ScanHealth','RestoreHealth')][string]$Operation='RestoreHealth')
    $dismArgs = "/Online /Cleanup-Image /$Operation"
    Write-Host "   Running DISM $dismArgs ..." -ForegroundColor Cyan
    $p = Start-Process -FilePath 'dism.exe' -ArgumentList $dismArgs -NoNewWindow -Wait -PassThru
    return [PSCustomObject]@{ Tool="DISM /$Operation"; ExitCode=$p.ExitCode }
}

# --------------------------------------------------------------------------
#  Storage
# --------------------------------------------------------------------------
function Invoke-BSDiskScan {
    <# Online, non-destructive NTFS scan (chkdsk /scan). No reboot required. #>
    [CmdletBinding()] param([string]$Drive = $env:SystemDrive.TrimEnd(':'))
    Write-Host "   Running online scan: chkdsk ${Drive}: /scan ..." -ForegroundColor Cyan
    $p = Start-Process -FilePath 'chkdsk.exe' -ArgumentList "${Drive}: /scan" -NoNewWindow -Wait -PassThru
    return [PSCustomObject]@{ Tool="chkdsk ${Drive}: /scan"; ExitCode=$p.ExitCode }
}

function Request-BSDiskRepair {
    <# Schedules a full offline chkdsk /f /r at next boot (reboot required). #>
    [CmdletBinding()] param([string]$Drive = $env:SystemDrive.TrimEnd(':'))
    Write-Host "   Scheduling full repair: chkdsk ${Drive}: /f /r at next restart..." -ForegroundColor Yellow
    # Pipe 'Y' to confirm scheduling when the volume is in use.
    $out = cmd.exe /c "echo Y| chkdsk ${Drive}: /f /r" 2>&1
    return [PSCustomObject]@{ Tool="chkdsk ${Drive}: /f /r (scheduled)"; Detail=($out | Select-Object -Last 3) }
}

# --------------------------------------------------------------------------
#  Memory
# --------------------------------------------------------------------------
function Start-BSMemoryDiagnostic {
    <# Launches the Windows Memory Diagnostic scheduler UI (mdsched). #>
    [CmdletBinding()] param()
    Write-Host '   Launching Windows Memory Diagnostic (mdsched)...' -ForegroundColor Cyan
    Start-Process -FilePath 'mdsched.exe' -ErrorAction SilentlyContinue | Out-Null
    return [PSCustomObject]@{ Tool='Windows Memory Diagnostic'; Note='Choose "Restart now" or "on next start". Results appear in the System log afterwards.' }
}

# --------------------------------------------------------------------------
#  Driver Verifier  (ADVANCED - can cause boot loops; recovery documented)
# --------------------------------------------------------------------------
function Invoke-BSDriverVerifier {
    <#
        Controls Driver Verifier.
          Query      - show current settings
          EnableAll  - standard checks on ALL drivers (aggressive)
          EnableList - standard checks on a named list of .sys files
          Reset      - clear all verifier settings
        WARNING: enabling verification can prevent boot. Recovery: boot Safe
        Mode (or Recovery > Command Prompt) and run 'verifier /reset'.
    #>
    [CmdletBinding()]
    param(
        [ValidateSet('Query','EnableAll','EnableList','Reset')][string]$Action='Query',
        [string[]]$Drivers
    )
    switch ($Action) {
        'Query'     { & verifier /querysettings }
        'Reset'     { & verifier /reset;  Write-Host '   Driver Verifier cleared. Reboot to apply.' -ForegroundColor Green }
        'EnableAll' {
            & verifier /standard /all
            Write-Host '   Standard verification enabled on ALL drivers. Reboot to begin.' -ForegroundColor Yellow
            Write-Host '   If the PC fails to boot: Safe Mode -> verifier /reset.' -ForegroundColor Yellow
        }
        'EnableList' {
            if (-not $Drivers -or $Drivers.Count -eq 0) { throw 'Provide -Drivers (e.g. nvlddmkm.sys rt640x64.sys).' }
            & verifier /standard /driver $Drivers
            Write-Host ("   Standard verification enabled on: {0}. Reboot to begin." -f ($Drivers -join ', ')) -ForegroundColor Yellow
        }
    }
    return [PSCustomObject]@{ Action="verifier ($Action)"; Drivers=($Drivers -join ', ') }
}

# --------------------------------------------------------------------------
#  Common targeted fixes
# --------------------------------------------------------------------------
function Disable-BSFastStartup {
    <# Disables Fast Startup (HiberbootEnabled=0) - common BSOD/driver-power fix. #>
    [CmdletBinding()] param()
    $key = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
    try {
        Set-ItemProperty -Path $key -Name 'HiberbootEnabled' -Value 0 -Type DWord -ErrorAction Stop
        return [PSCustomObject]@{ Action='Disable Fast Startup'; Result='HiberbootEnabled set to 0' }
    } catch {
        return [PSCustomObject]@{ Action='Disable Fast Startup'; Result="Failed: $($_.Exception.Message)" }
    }
}

function Clear-BSTempFiles {
    [CmdletBinding()] param()
    $paths = @($env:TEMP, (Join-Path $env:SystemRoot 'Temp'))
    $freed = [int64]0
    foreach ($p in $paths) {
        if (Test-Path $p) {
            try {
                $before = (Get-ChildItem $p -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
                Get-ChildItem $p -Recurse -Force -ErrorAction SilentlyContinue |
                    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                if ($before) { $freed += [int64]$before }
            } catch { }
        }
    }
    return [PSCustomObject]@{ Action='Clear temp files'; FreedMB=[math]::Round($freed/1MB,1) }
}

function Reset-BSWindowsUpdate {
    <# Resets Windows Update components (renames SoftwareDistribution & catroot2). #>
    [CmdletBinding()] param()
    $services = 'wuauserv','bits','cryptsvc','msiserver'
    foreach ($s in $services) { Stop-Service $s -Force -ErrorAction SilentlyContinue }
    $suffix = Get-Date -Format 'yyyyMMddHHmmss'
    foreach ($folder in @((Join-Path $env:SystemRoot 'SoftwareDistribution'), (Join-Path $env:SystemRoot 'System32\catroot2'))) {
        if (Test-Path $folder) {
            try { Rename-Item -Path $folder -NewName ("{0}.bak_{1}" -f (Split-Path $folder -Leaf), $suffix) -ErrorAction SilentlyContinue } catch { }
        }
    }
    foreach ($s in $services) { Start-Service $s -ErrorAction SilentlyContinue }
    return [PSCustomObject]@{ Action='Reset Windows Update components'; Result='Caches renamed; services restarted' }
}

function Restore-BSPowerPlan {
    <# Resets the active power scheme to Balanced defaults. #>
    [CmdletBinding()] param()
    try {
        & powercfg /restoredefaultschemes | Out-Null
        & powercfg /setactive SCHEME_BALANCED | Out-Null
        return [PSCustomObject]@{ Action='Reset power plan'; Result='Defaults restored; Balanced active' }
    } catch {
        return [PSCustomObject]@{ Action='Reset power plan'; Result="Failed: $($_.Exception.Message)" }
    }
}

Export-ModuleMember -Function *-BS*
