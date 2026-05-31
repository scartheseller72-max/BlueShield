#requires -Version 5.1
<#
    BlueShield.Diagnostics.psm1
    Read-only collection: system snapshot, BSOD history, dump enumeration,
    bugcheck decoding, driver health, storage and memory state.
#>

# --------------------------------------------------------------------------
#  System snapshot
# --------------------------------------------------------------------------
function Get-BSSystemSnapshot {
    [CmdletBinding()] param()
    $os   = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $cs   = Get-CimInstance Win32_ComputerSystem  -ErrorAction SilentlyContinue
    $bios = Get-CimInstance Win32_BIOS            -ErrorAction SilentlyContinue
    $cpu  = Get-CimInstance Win32_Processor        -ErrorAction SilentlyContinue | Select-Object -First 1

    $lastBoot = if ($os) { $os.LastBootUpTime } else { $null }
    $uptime   = if ($lastBoot) { (Get-Date) - $lastBoot } else { $null }

    [PSCustomObject]@{
        ComputerName = $env:COMPUTERNAME
        OS           = if ($os) { $os.Caption } else { 'Unknown' }
        Version      = if ($os) { $os.Version } else { '' }
        Build        = if ($os) { $os.BuildNumber } else { '' }
        Architecture = if ($os) { $os.OSArchitecture } else { '' }
        InstallDate  = if ($os) { $os.InstallDate } else { $null }
        LastBoot     = $lastBoot
        UptimeHours  = if ($uptime) { [math]::Round($uptime.TotalHours,1) } else { $null }
        Manufacturer = if ($cs) { $cs.Manufacturer } else { '' }
        Model        = if ($cs) { $cs.Model } else { '' }
        CPU          = if ($cpu) { ($cpu.Name).Trim() } else { '' }
        Cores        = if ($cpu) { $cpu.NumberOfCores } else { $null }
        LogicalCPUs  = if ($cpu) { $cpu.NumberOfLogicalProcessors } else { $null }
        RAM_GB       = if ($cs) { [math]::Round($cs.TotalPhysicalMemory/1GB,1) } else { $null }
        BIOS         = if ($bios) { $bios.SMBIOSBIOSVersion } else { '' }
        BIOSDate     = if ($bios) { $bios.ReleaseDate } else { $null }
    }
}

function Get-BSMemoryModules {
    [CmdletBinding()] param()
    try {
        Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop | ForEach-Object {
            [PSCustomObject]@{
                Slot       = $_.DeviceLocator
                Capacity_GB= [math]::Round($_.Capacity/1GB,0)
                Speed_MHz  = $_.Speed
                Manufacturer = $_.Manufacturer
                PartNumber = if ($_.PartNumber) { ($_.PartNumber).Trim() } else { '' }
            }
        }
    } catch { @() }
}

# --------------------------------------------------------------------------
#  Bugcheck catalog
# --------------------------------------------------------------------------
function Get-BSBugCheckCatalog {
    param([string]$DataPath)
    if (-not $DataPath) {
        $DataPath = Join-Path $PSScriptRoot '..\data\BugCheckCodes.json'
    }
    if (Test-Path $DataPath) {
        try { return (Get-Content -Raw -Path $DataPath -ErrorAction Stop | ConvertFrom-Json) }
        catch { return $null }
    }
    return $null
}

function Resolve-BSBugCheck {
    <# Maps a bugcheck code (0x.., decimal, or '133') to a catalog entry. #>
    param(
        [Parameter(Mandatory)]$Code,
        [object]$Catalog
    )
    $num = $null
    try {
        if ($Code -is [string]) {
            $clean = ($Code.Trim()) -replace '^0x',''
            $num = [Convert]::ToInt64($clean,16)
        } else {
            $num = [int64]$Code
        }
    } catch {
        $num = $null
    }
    $hex = if ($null -ne $num) { ('0x{0:X8}' -f $num) } else { [string]$Code }

    if (-not $Catalog) { $Catalog = Get-BSBugCheckCatalog }
    $entry = $null
    if ($Catalog) {
        $prop = $Catalog.PSObject.Properties | Where-Object { $_.Name -ieq $hex } | Select-Object -First 1
        if ($prop) { $entry = $prop.Value }
    }

    [PSCustomObject]@{
        Code        = $hex
        Name        = if ($entry) { $entry.name } else { 'UNKNOWN_BUGCHECK' }
        Description = if ($entry) { $entry.description } else { 'No catalog entry for this code. Run WinDbg !analyze -v on the dump for details.' }
        Causes      = if ($entry) { $entry.causes } else { @() }
        Fixes       = if ($entry) { $entry.fixes } else { @('Analyze the crash dump with WinDbg (option 3).','Run sfc /scannow and DISM /RestoreHealth.','Update drivers and firmware.') }
        Known       = [bool]$entry
    }
}

# --------------------------------------------------------------------------
#  BSOD history (event log)
# --------------------------------------------------------------------------
function Get-BSBSODHistory {
    <# Parses System event log BugCheck (1001) events. #>
    [CmdletBinding()] param([int]$MaxEvents = 50)
    $out = New-Object System.Collections.Generic.List[object]
    $events = @()
    try {
        $events = Get-WinEvent -FilterHashtable @{ LogName='System'; Id=1001 } -MaxEvents $MaxEvents -ErrorAction Stop
    } catch {
        $events = @()
    }
    foreach ($e in $events) {
        $m = $e.Message
        if (-not $m) { continue }
        if ($m -notmatch 'bugcheck') { continue }
        $code = $null; $params = $null; $dump = $null
        if ($m -match 'bugcheck was:\s*(0x[0-9A-Fa-f]+)\s*\(([^)]*)\)') {
            $code = $matches[1]; $params = $matches[2]
        } elseif ($m -match '(0x[0-9A-Fa-f]{8})') {
            $code = $matches[1]
        }
        if ($m -match 'saved in:\s*(.+?\.[Dd][Mm][Pp])') { $dump = $matches[1].Trim() }
        $out.Add([PSCustomObject]@{
            Time       = $e.TimeCreated
            BugCheck   = $code
            Parameters = $params
            DumpFile   = $dump
        })
    }
    return $out
}

function Get-BSUnexpectedShutdowns {
    <# Kernel-Power (41) and EventLog (6008) dirty/unexpected shutdowns. #>
    [CmdletBinding()] param([int]$MaxEvents = 20)
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($id in 41,6008) {
        try {
            $ev = Get-WinEvent -FilterHashtable @{ LogName='System'; Id=$id } -MaxEvents $MaxEvents -ErrorAction SilentlyContinue
            foreach ($e in $ev) {
                $note = if ($id -eq 41) { 'Kernel-Power 41: rebooted without a clean shutdown' } else { 'EventLog 6008: previous shutdown was unexpected' }
                $out.Add([PSCustomObject]@{ Time = $e.TimeCreated; EventId = $id; Note = $note })
            }
        } catch { }
    }
    return ($out | Sort-Object Time -Descending)
}

# --------------------------------------------------------------------------
#  Dump files
# --------------------------------------------------------------------------
function Get-BSDumpFiles {
    [CmdletBinding()] param()
    $list = New-Object System.Collections.Generic.List[object]
    $mem  = Join-Path $env:SystemRoot 'MEMORY.DMP'
    if (Test-Path $mem) {
        $f = Get-Item $mem -ErrorAction SilentlyContinue
        if ($f) {
            $list.Add([PSCustomObject]@{
                Type='Kernel/Complete'; Path=$f.FullName
                SizeMB=[math]::Round($f.Length/1MB,1); Modified=$f.LastWriteTime
            })
        }
    }
    $mini = Join-Path $env:SystemRoot 'Minidump'
    if (Test-Path $mini) {
        Get-ChildItem -Path $mini -Filter '*.dmp' -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | ForEach-Object {
                $list.Add([PSCustomObject]@{
                    Type='Minidump'; Path=$_.FullName
                    SizeMB=[math]::Round($_.Length/1MB,2); Modified=$_.LastWriteTime
                })
            }
    }
    return $list
}

function Read-BSDumpHeader {
    <#
        Reads the bugcheck code directly from a kernel dump header without a
        debugger. Works on full/kernel/automatic dumps (PAGEDU64). Minidumps
        (MDMP) are flagged for WinDbg/event-log analysis.
    #>
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path $Path)) { return $null }
    $fs = $null; $br = $null
    try {
        $fs = [System.IO.File]::OpenRead($Path)
        $br = New-Object System.IO.BinaryReader($fs)
        $sig = [System.Text.Encoding]::ASCII.GetString($br.ReadBytes(8))
        if ($sig -like 'PAGEDU64*' -or $sig -like 'PAGEDUMP*') {
            [void]$fs.Seek(0x38,[System.IO.SeekOrigin]::Begin)
            $code = $br.ReadUInt32()
            [void]$fs.Seek(0x40,[System.IO.SeekOrigin]::Begin)
            $p1 = $br.ReadUInt64(); $p2 = $br.ReadUInt64(); $p3 = $br.ReadUInt64(); $p4 = $br.ReadUInt64()
            return [PSCustomObject]@{
                Format   = 'Kernel dump (PAGEDU64)'
                BugCheck = ('0x{0:X8}' -f $code)
                Param1   = ('0x{0:X}' -f $p1)
                Param2   = ('0x{0:X}' -f $p2)
                Param3   = ('0x{0:X}' -f $p3)
                Param4   = ('0x{0:X}' -f $p4)
            }
        } elseif ($sig -like 'MDMP*') {
            return [PSCustomObject]@{
                Format = 'Minidump (MDMP)'; BugCheck = $null
                Param1=$null;Param2=$null;Param3=$null;Param4=$null
            }
        } else {
            return [PSCustomObject]@{
                Format = "Unknown ($sig)"; BugCheck=$null
                Param1=$null;Param2=$null;Param3=$null;Param4=$null
            }
        }
    } catch {
        return $null
    } finally {
        if ($br) { $br.Dispose() }
        if ($fs) { $fs.Dispose() }
    }
}

# --------------------------------------------------------------------------
#  Driver health & recent changes
# --------------------------------------------------------------------------
function Get-BSProblemDevices {
    [CmdletBinding()] param()
    try {
        Get-PnpDevice -ErrorAction Stop |
            Where-Object { $_.Status -ne 'OK' -and $_.Status -ne 'Unknown' } |
            Select-Object Status, Class, FriendlyName, InstanceId
    } catch { @() }
}

function Get-BSRecentDrivers {
    <# Third-party .sys files modified in the last N days (correlate with crash onset). #>
    [CmdletBinding()] param([int]$Days = 30)
    $cut = (Get-Date).AddDays(-$Days)
    $drvDir = Join-Path $env:SystemRoot 'System32\drivers'
    try {
        Get-ChildItem -Path $drvDir -Filter '*.sys' -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -gt $cut } |
            Sort-Object LastWriteTime -Descending |
            Select-Object Name, LastWriteTime, @{ n='SizeKB'; e={ [math]::Round($_.Length/1KB,0) } }
    } catch { @() }
}

function Get-BSThirdPartyDrivers {
    [CmdletBinding()] param([int]$Top = 25)
    try {
        Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop |
            Where-Object { $_.DriverProviderName -and $_.DriverProviderName -notmatch 'Microsoft' } |
            Select-Object DeviceName, DriverProviderName, DriverVersion, DriverDate |
            Sort-Object DriverDate -Descending | Select-Object -First $Top
    } catch { @() }
}

function Get-BSRecentUpdates {
    [CmdletBinding()] param([int]$Count = 15)
    try {
        Get-HotFix -ErrorAction Stop | Sort-Object InstalledOn -Descending |
            Select-Object -First $Count HotFixID, Description, InstalledOn
    } catch { @() }
}

# --------------------------------------------------------------------------
#  Storage & memory state
# --------------------------------------------------------------------------
function Get-BSStorageHealth {
    [CmdletBinding()] param()
    $out = New-Object System.Collections.Generic.List[object]
    try {
        Get-PhysicalDisk -ErrorAction Stop | ForEach-Object {
            $rc = $_ | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
            $out.Add([PSCustomObject]@{
                Disk          = $_.FriendlyName
                Media         = $_.MediaType
                Size_GB       = [math]::Round($_.Size/1GB,0)
                Health        = $_.HealthStatus
                Operational   = ($_.OperationalStatus -join ',')
                Temp_C        = if ($rc) { $rc.Temperature } else { $null }
                Wear_Pct      = if ($rc) { $rc.Wear } else { $null }
                ReadErrors    = if ($rc) { $rc.ReadErrorsTotal } else { $null }
                PowerOnHours  = if ($rc) { $rc.PowerOnHours } else { $null }
            })
        }
    } catch { }
    return $out
}

function Get-BSVolumeStatus {
    [CmdletBinding()] param()
    try {
        Get-Volume -ErrorAction Stop | Where-Object { $_.DriveLetter } | ForEach-Object {
            [PSCustomObject]@{
                Drive   = $_.DriveLetter
                Label   = $_.FileSystemLabel
                FS      = $_.FileSystem
                Health  = $_.HealthStatus
                Free_GB = [math]::Round($_.SizeRemaining/1GB,1)
                Size_GB = [math]::Round($_.Size/1GB,1)
            }
        }
    } catch { @() }
}

function Get-BSMemoryDiagnosticResults {
    <# Reads results of the last Windows Memory Diagnostic run from the event log. #>
    [CmdletBinding()] param([int]$MaxEvents = 5)
    try {
        Get-WinEvent -FilterHashtable @{ LogName='System'; ProviderName='Microsoft-Windows-MemoryDiagnostics-Results' } -MaxEvents $MaxEvents -ErrorAction Stop |
            ForEach-Object {
                [PSCustomObject]@{ Time = $_.TimeCreated; Id = $_.Id; Result = $_.Message }
            }
    } catch { @() }
}

# --------------------------------------------------------------------------
#  Security posture & driver risk (defensive)
# --------------------------------------------------------------------------
function Get-BSSecurityPosture {
    <# Summarizes Secure Boot, Microsoft Defender and BitLocker status. #>
    [CmdletBinding()] param()
    $secureBoot = 'Unknown'
    try { $secureBoot = if (Confirm-SecureBootUEFI) { 'Enabled' } else { 'Disabled' } }
    catch { $secureBoot = 'Unknown (legacy BIOS or not supported)' }

    $rtp = 'Unknown'; $avEnabled = 'Unknown'; $sigAge = $null; $tamper = 'Unknown'
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        $rtp       = [string]$mp.RealTimeProtectionEnabled
        $avEnabled = [string]$mp.AntivirusEnabled
        $sigAge    = $mp.AntivirusSignatureAge
        $tamper    = [string]$mp.IsTamperProtected
    } catch { }

    $bl = 'Unknown'
    try {
        $vols = Get-BitLockerVolume -ErrorAction Stop
        if ($vols) { $bl = (($vols | ForEach-Object { '{0}:{1}' -f $_.MountPoint, $_.ProtectionStatus }) -join '; ') }
    } catch { $bl = 'Unavailable (needs admin / not supported)' }

    [PSCustomObject]@{
        SecureBoot               = $secureBoot
        DefenderRealTime         = $rtp
        DefenderAVEnabled        = $avEnabled
        DefenderSignatureAgeDays = $sigAge
        TamperProtection         = $tamper
        BitLocker                = $bl
    }
}

function Get-BSDriverRiskScore {
    <#
        Scores installed kernel drivers (System32\drivers\*.sys) for risk using
        Authenticode signature state, file age, and an indicative list of
        publicly-known vulnerable/abused (BYOVD) drivers. Purely defensive: it
        warns about risky drivers present on the system. For the authoritative,
        regularly-updated list see the LOLDrivers project (loldrivers.io).
    #>
    [CmdletBinding()] param([int]$Top = 25)
    $knownVulnerable = @(
        'rtcore64.sys','rtcore32.sys','gdrv.sys','gdrv2.sys','dbutil_2_3.sys','dbutildrv2.sys',
        'asrdrv101.sys','asrdrv102.sys','asio.sys','asio64.sys','iqvw64e.sys','iqvw32e.sys',
        'winring0x64.sys','winring0.sys','msio64.sys','enetechio64.sys','naldrv.sys',
        'capcom.sys','speedfan.sys','atillk64.sys'
    )
    $drvDir = Join-Path $env:SystemRoot 'System32\drivers'
    $out = New-Object System.Collections.Generic.List[object]
    $files = @()
    try { $files = Get-ChildItem -Path $drvDir -Filter '*.sys' -ErrorAction SilentlyContinue } catch { $files = @() }
    foreach ($f in $files) {
        $score = 0
        $reasons = New-Object System.Collections.Generic.List[string]
        if ($knownVulnerable -contains $f.Name.ToLower()) { $score += 100; $reasons.Add('known-vulnerable (BYOVD)') }
        $sig = $null
        try { $sig = Get-AuthenticodeSignature -FilePath $f.FullName -ErrorAction SilentlyContinue } catch { }
        $sigStatus = if ($sig) { [string]$sig.Status } else { 'Unknown' }
        if ($sig -and $sig.Status -ne 'Valid') { $score += 50; $reasons.Add("signature: $sigStatus") }
        $ageDays = [int]((Get-Date) - $f.LastWriteTime).TotalDays
        if ($ageDays -gt 1825) { $score += 15; $reasons.Add('older than 5 years') }
        elseif ($ageDays -gt 1095) { $score += 8; $reasons.Add('older than 3 years') }
        if ($score -gt 0) {
            $out.Add([PSCustomObject]@{
                Driver    = $f.Name
                RiskScore = $score
                Signature = $sigStatus
                AgeDays   = $ageDays
                Reasons   = ($reasons -join '; ')
            })
        }
    }
    return ($out | Sort-Object RiskScore -Descending | Select-Object -First $Top)
}

Export-ModuleMember -Function *-BS*
