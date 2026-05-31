@{
    RootModule        = 'BlueShield.Remediation.psm1'
    ModuleVersion     = '1.1.0'
    GUID              = '36ebffbd-1c2c-453f-8c16-8cee45af05e4'
    Author            = 'BlueShield Project'
    CompanyName       = 'BlueShield Project'
    Copyright         = '(c) 2026 BlueShield Project. MIT License.'
    Description       = 'Repair actions for BlueShield: SFC, DISM, CHKDSK, Windows Memory Diagnostic, Driver Verifier control and common targeted fixes.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Invoke-BSSfcScan','Invoke-BSDism','Invoke-BSDiskScan','Request-BSDiskRepair',
        'Start-BSMemoryDiagnostic','Invoke-BSDriverVerifier','Disable-BSFastStartup',
        'Clear-BSTempFiles','Reset-BSWindowsUpdate','Restore-BSPowerPlan'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{ PSData = @{ Tags = @('BSOD','Repair','SFC','DISM','BlueShield') } }
}
