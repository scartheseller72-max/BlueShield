# BlueShield Roadmap

This roadmap tracks the larger upgrade plan. Items shipped in **1.1.0** are marked
done; the rest are planned and scoped honestly so contributors know where to help.

## Shipped in 1.1.0

- [x] PowerShell module manifests (`.psd1`) for all five modules
- [x] Configuration system (`data/BlueShield.config.json` + `Get-BSConfig`)
- [x] Structured JSON-lines logging (`Initialize-BSLog` / `Write-BSLog`)
- [x] Expanded bugcheck database (57 stop codes)
- [x] JSON and CSV export in addition to HTML (`Export-BSReport`)
- [x] New CLI parameters: `-OutputFormat`, `-OutputPath`, `-ConfigPath`, `-LogLevel`, `-NoReport`
- [x] Security posture check: Secure Boot, Defender, BitLocker (`Get-BSSecurityPosture`)
- [x] Driver risk scoring: signature + age + known-vulnerable list (`Get-BSDriverRiskScore`)
- [x] Pester test suite and GitHub Actions CI (PSScriptAnalyzer + Pester)

## Planned

### High priority
- [ ] Grow the bugcheck database toward 100+ codes with extra fields
      (`severity`, `frequency`, `relatedCodes`) and surface them in the report.
- [ ] HTML report v2: inline SVG charts (crash frequency over time, driver-age
      distribution), collapsible sections, health score, light/dark toggle,
      previous-report comparison.
- [ ] Full comment-based help on every public function (`Get-Help ... -Full`).

### Medium priority
- [ ] Remote diagnostics over WinRM (`Invoke-BSRemoteScan`, `-ComputerName`,
      `-Credential`) with parallel collection.
- [ ] Advanced diagnostics: boot-performance analysis (Diagnostics-Performance
      log), service dependency/failure mapping, scheduled-task health,
      Hyper-V/VHD checks.
- [ ] Deeper security posture: per-driver Authenticode report, suspicious
      auto-start services, rootkit indicators.

### Lower priority
- [ ] Auto-update from GitHub releases (`Test-BSUpdate`).
- [ ] Plugin system: drop-in `plugins/*.psm1` discovered at runtime.
- [ ] Distribution: PowerShell Gallery, Chocolatey and Scoop packages; signed
      releases via CI.
- [ ] Performance profiling harness for long-running diagnostics.

Contributions toward any of these are welcome - see `CONTRIBUTING.md`.
