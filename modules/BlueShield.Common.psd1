@{
    RootModule        = 'BlueShield.Common.psm1'
    ModuleVersion     = '1.1.0'
    GUID              = '9fa002f3-26e9-4aa4-a4c3-e323144c995f'
    Author            = 'BlueShield Project'
    CompanyName       = 'BlueShield Project'
    Copyright         = '(c) 2026 BlueShield Project. MIT License.'
    Description       = 'Shared utilities for the BlueShield BSOD toolkit: privilege handling, console UI, structured logging, configuration and HTML helpers.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Get-BSVersion','Test-BSAdmin','Assert-BSAdmin','Write-BSBanner','Write-BSSection',
        'Write-BSItem','Write-BSStatus','Read-BSConfirm','Read-BSChoice','New-BSReportRoot',
        'ConvertTo-BSHtmlSafe','ConvertTo-BSHtmlTable','Initialize-BSLog','Write-BSLog','Get-BSConfig'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{ PSData = @{ Tags = @('BSOD','Windows','Diagnostics','Troubleshooting','BlueShield') } }
}
