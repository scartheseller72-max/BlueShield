@{
    RootModule        = 'BlueShield.Diagnostics.psm1'
    ModuleVersion     = '1.1.0'
    GUID              = '9a15a584-d50d-407a-aa69-68822f383a56'
    Author            = 'BlueShield Project'
    CompanyName       = 'BlueShield Project'
    Copyright         = '(c) 2026 BlueShield Project. MIT License.'
    Description       = 'Read-only diagnostics for BlueShield: system snapshot, BSOD history, dump enumeration, bugcheck decoding, driver/storage/memory state, security posture and driver risk scoring.'
    PowerShellVersion = '5.1'
    RequiredModules   = @()
    FunctionsToExport = @(
        'Get-BSSystemSnapshot','Get-BSMemoryModules','Get-BSBugCheckCatalog','Resolve-BSBugCheck',
        'Get-BSBSODHistory','Get-BSUnexpectedShutdowns','Get-BSDumpFiles','Read-BSDumpHeader',
        'Get-BSProblemDevices','Get-BSRecentDrivers','Get-BSThirdPartyDrivers','Get-BSRecentUpdates',
        'Get-BSStorageHealth','Get-BSVolumeStatus','Get-BSMemoryDiagnosticResults',
        'Get-BSSecurityPosture','Get-BSDriverRiskScore'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{ PSData = @{ Tags = @('BSOD','Windows','Diagnostics','BlueShield') } }
}
