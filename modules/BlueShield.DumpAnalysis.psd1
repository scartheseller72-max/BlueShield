@{
    RootModule        = 'BlueShield.DumpAnalysis.psm1'
    ModuleVersion     = '1.1.0'
    GUID              = '5da0892c-024c-46e5-81aa-8652f5df67de'
    Author            = 'BlueShield Project'
    CompanyName       = 'BlueShield Project'
    Copyright         = '(c) 2026 BlueShield Project. MIT License.'
    Description       = 'Crash-dump analysis for BlueShield: locates the Windows debugger and runs !analyze -v, parsing the key fields.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @('Find-BSDebugger','Get-BSDebuggerInstallHint','Invoke-BSDumpAnalysis')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{ PSData = @{ Tags = @('BSOD','WinDbg','CrashDump','BlueShield') } }
}
