# Changelog

All notable changes to BlueShield are documented in this file.
The format follows Keep a Changelog, and the project adheres to Semantic Versioning.

## [1.1.0] - 2026-05-31

### Added
- Security posture check: Secure Boot, Microsoft Defender and BitLocker status (`Get-BSSecurityPosture`).
- Driver risk scoring based on Authenticode signature state, file age and a known-vulnerable (BYOVD) driver list (`Get-BSDriverRiskScore`). Purely defensive.
- JSON and CSV report export alongside HTML (`Export-BSReport`), with a new export menu option.
- Structured JSON-lines logging (`Initialize-BSLog`, `Write-BSLog`) and a configuration file (`data/BlueShield.config.json`, `Get-BSConfig`).
- PowerShell module manifests (`.psd1`) for all five modules.
- Pester test suite (`tests/`) and a GitHub Actions CI workflow (manifest validation + PSScriptAnalyzer + Pester).
- 18 additional bugcheck codes; the catalog now covers 57 stop codes.
- New CLI parameters: `-OutputFormat`, `-OutputPath`, `-ConfigPath`, `-LogLevel`, `-NoReport`.
- Project docs: `CONTRIBUTING.md`, `SECURITY.md`, `ROADMAP.md`, `.gitignore`.

### Changed
- Report data collection refactored into a single `Get-BSReportData` collector shared by the Full diagnostic and the export menu.

## [1.0.0] - 2026-05-31

### Added
- Initial public release.
- Interactive, menu-driven launcher (`BlueShield.ps1`) with self-elevation.
- System snapshot (OS, firmware, CPU, RAM, uptime).
- BSOD history parsing from the System event log (BugCheck 1001) with
  unexpected-shutdown correlation (Kernel-Power 41, EventLog 6008).
- Crash-dump enumeration for `C:\Windows\Minidump` and `MEMORY.DMP`.
- Debugger-free bugcheck extraction from kernel dump headers (PAGEDU64).
- Automated WinDbg / kd `!analyze -v` integration with field parsing.
- Built-in bugcheck reference database covering 39 common stop codes with
  causes and recommended fixes.
- System integrity repair (`sfc /scannow`, `DISM /RestoreHealth`).
- Storage health (SMART reliability counters), online `chkdsk /scan`, and
  scheduled offline `chkdsk /f /r`.
- Windows Memory Diagnostic scheduling and previous-result retrieval.
- Driver health: problem-device enumeration, recently changed drivers, and
  third-party driver inventory.
- Driver Verifier control (query / enable list / enable all / reset) with
  recovery guidance.
- Guided, reversible repairs: disable Fast Startup, reset Windows Update
  components, reset power plan, clear temporary files.
- Self-contained, styled HTML health report.
- Session logging via PowerShell transcript.
