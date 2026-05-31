#requires -Version 5.1
<#
    BlueShield.DumpAnalysis.psm1
    Locates the Windows debugging tools (kd.exe / cdb.exe) and runs an
    automated "!analyze -v" against a crash dump, then parses the key fields.
#>

function Find-BSDebugger {
    <# Returns the path to kd.exe or cdb.exe if available, else $null. #>
    [CmdletBinding()] param()
    $candidates = New-Object System.Collections.Generic.List[string]

    $roots = @(
        (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\Debuggers\x64'),
        (Join-Path $env:ProgramFiles        'Windows Kits\10\Debuggers\x64'),
        (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\11\Debuggers\x64'),
        (Join-Path $env:ProgramFiles        'Windows Kits\11\Debuggers\x64')
    )
    foreach ($r in $roots) {
        foreach ($exe in 'kd.exe','cdb.exe') {
            $p = Join-Path $r $exe
            if (Test-Path $p) { $candidates.Add($p) }
        }
    }
    # WinDbgX (Store / winget) often puts kd on PATH
    foreach ($exe in 'kd.exe','cdb.exe') {
        $cmd = Get-Command $exe -ErrorAction SilentlyContinue
        if ($cmd) { $candidates.Add($cmd.Source) }
    }
    # WinDbgX package location
    $wdbgx = Get-ChildItem -Path (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps') -Filter 'kd.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($wdbgx) { $candidates.Add($wdbgx.FullName) }

    return ($candidates | Where-Object { $_ } | Select-Object -Unique | Select-Object -First 1)
}

function Get-BSDebuggerInstallHint {
    return @"
Windows debugging tools (kd.exe / cdb.exe) were not found.
Install one of the following on the target machine, then re-run analysis:

  Option A - WinDbg (recommended, via winget):
      winget install --id Microsoft.WinDbg -e

  Option B - Windows SDK 'Debugging Tools for Windows' only:
      Download the Windows SDK installer and tick ONLY
      'Debugging Tools for Windows'. kd.exe will appear under
      C:\Program Files (x86)\Windows Kits\10\Debuggers\x64\

After installing, BlueShield will detect it automatically.
"@
}

function Invoke-BSDumpAnalysis {
    <#
        Runs the debugger non-interactively against a dump and returns a
        structured result plus the full !analyze -v text.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$DumpPath,
        [string]$Debugger,
        [string]$SymbolPath = 'srv*C:\Symbols*https://msdl.microsoft.com/download/symbols',
        [int]$TimeoutSeconds = 240
    )
    if (-not (Test-Path $DumpPath)) { throw "Dump file not found: $DumpPath" }
    if (-not $Debugger) { $Debugger = Find-BSDebugger }
    if (-not $Debugger) {
        return [PSCustomObject]@{
            DumpPath = $DumpPath; Analyzed = $false
            Hint = (Get-BSDebuggerInstallHint)
        }
    }

    $stamp   = [IO.Path]::GetFileNameWithoutExtension($DumpPath)
    $logFile = Join-Path $env:TEMP ("bs_analyze_{0}_{1:HHmmss}.log" -f $stamp, (Get-Date))
    $cmds    = '.symfix; .reload; !analyze -v; lmnt; q'

    $argList = @(
        '-z', ('"{0}"' -f $DumpPath),
        '-y', ('"{0}"' -f $SymbolPath),
        '-logo', ('"{0}"' -f $logFile),
        '-c', ('"{0}"' -f $cmds)
    )

    Write-Verbose "Launching: `"$Debugger`" $($argList -join ' ')"
    $proc = $null
    try {
        $proc = Start-Process -FilePath $Debugger -ArgumentList $argList -NoNewWindow -PassThru -ErrorAction Stop
        if (-not $proc.WaitForExit($TimeoutSeconds * 1000)) {
            try { $proc.Kill() } catch { }
            Write-Warning "Debugger exceeded ${TimeoutSeconds}s and was terminated (partial log kept)."
        }
    } catch {
        return [PSCustomObject]@{ DumpPath=$DumpPath; Analyzed=$false; Hint="Failed to launch debugger: $($_.Exception.Message)" }
    }

    $text = ''
    if (Test-Path $logFile) {
        Start-Sleep -Milliseconds 300
        $text = Get-Content -Raw -Path $logFile -ErrorAction SilentlyContinue
    }

    $grab = {
        param($pattern)
        if ($text -and ($text -match $pattern)) { return $matches[1].Trim() }
        return $null
    }

    [PSCustomObject]@{
        DumpPath       = $DumpPath
        Analyzed       = [bool]$text
        BugCheckCode   = (& $grab 'BugCheck\s+([0-9A-Fa-f]{1,8})')
        BugCheckArgs   = (& $grab 'BugCheck\s+[0-9A-Fa-f]{1,8},\s*\{([^}]*)\}')
        ProcessName    = (& $grab 'PROCESS_NAME:\s*(.+)')
        ModuleName     = (& $grab 'MODULE_NAME:\s*(\S+)')
        ImageName      = (& $grab 'IMAGE_NAME:\s*(\S+)')
        FailureBucket  = (& $grab 'FAILURE_BUCKET_ID:\s*(\S+)')
        StackText      = (& $grab '(?s)STACK_TEXT:\s*(.+?)\n\n')
        Debugger       = $Debugger
        LogFile        = $logFile
        FullOutput     = $text
    }
}

Export-ModuleMember -Function *-BS*
