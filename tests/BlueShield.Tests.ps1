#requires -Version 5.1
<#
    Pester v5 tests for BlueShield.
    Run locally:  Invoke-Pester -Path .\tests
#>

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $script:Root 'modules/BlueShield.Common.psm1')      -Force -DisableNameChecking
    Import-Module (Join-Path $script:Root 'modules/BlueShield.Diagnostics.psm1') -Force -DisableNameChecking
    Import-Module (Join-Path $script:Root 'modules/BlueShield.Reporting.psm1')   -Force -DisableNameChecking
    $script:DataPath = Join-Path $script:Root 'data/BugCheckCodes.json'
    $script:Catalog  = Get-BSBugCheckCatalog -DataPath $script:DataPath
}

Describe 'BugCheck catalog' {
    It 'loads the catalog' {
        $script:Catalog | Should -Not -BeNullOrEmpty
    }
    It 'contains at least 50 codes' {
        @($script:Catalog.PSObject.Properties).Count | Should -BeGreaterThan 49
    }
    It 'resolves a known code by hex' {
        $r = Resolve-BSBugCheck -Code '0x000000D1' -Catalog $script:Catalog
        $r.Name  | Should -Be 'DRIVER_IRQL_NOT_LESS_OR_EQUAL'
        $r.Known | Should -BeTrue
    }
    It 'normalizes a short code to 8-digit hex' {
        (Resolve-BSBugCheck -Code '133' -Catalog $script:Catalog).Code | Should -Be '0x00000133'
    }
    It 'handles an unknown code gracefully' {
        (Resolve-BSBugCheck -Code '0xABCDEF12' -Catalog $script:Catalog).Known | Should -BeFalse
    }
}

Describe 'HTML helpers' {
    It 'encodes HTML-sensitive characters' {
        ConvertTo-BSHtmlSafe '<a>&"' | Should -Be '&lt;a&gt;&amp;&quot;'
    }
    It 'builds a table from objects' {
        $html = ConvertTo-BSHtmlTable -InputObject @([pscustomobject]@{ A = 1; B = 'x' })
        $html | Should -Match '<table>'
        $html | Should -Match '<th>A</th>'
    }
    It 'returns empty text when there are no rows' {
        ConvertTo-BSHtmlTable -InputObject @() | Should -Match 'No data'
    }
}

Describe 'Catalog JSON file' {
    It 'is valid JSON' {
        { Get-Content $script:DataPath -Raw | ConvertFrom-Json } | Should -Not -Throw
    }
}

Describe 'Bugcheck HTML formatting' {
    It 'renders a resolved bugcheck to HTML' {
        $r = Resolve-BSBugCheck -Code '0x00000133' -Catalog $script:Catalog
        (Format-BSBugCheckHtml -Resolved $r) | Should -Match 'DPC_WATCHDOG_VIOLATION'
    }
}
