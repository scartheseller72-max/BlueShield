@{
    RootModule        = 'BlueShield.Reporting.psm1'
    ModuleVersion     = '1.1.0'
    GUID              = '8ea1660b-43b0-43c5-92fa-71ee468b0640'
    Author            = 'BlueShield Project'
    CompanyName       = 'BlueShield Project'
    Copyright         = '(c) 2026 BlueShield Project. MIT License.'
    Description       = 'Reporting for BlueShield: builds a self-contained HTML health report and exports HTML/JSON/CSV.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @('New-BSHealthReport','Format-BSBugCheckHtml','Export-BSReport')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{ PSData = @{ Tags = @('BSOD','Reporting','HTML','BlueShield') } }
}
