# Contributing to BlueShield

Thanks for your interest in improving BlueShield. Contributions of all sizes
are welcome: new bugcheck entries, diagnostics, fixes, docs and tests.

## Ground rules

- BlueShield is a **defensive, diagnostic** tool. Contributions must stay within
  that scope: reading diagnostic data and invoking built-in Windows maintenance
  utilities. Offensive tooling, exploit code or malware is out of scope and will
  be declined.
- Use only Windows in-box utilities or signed Microsoft tooling. Do not bundle
  third-party binaries.
- Keep everything PowerShell 5.1 compatible (no PowerShell 7-only syntax).

## Development setup

1. Clone the repository.
2. Open a PowerShell session (5.1 or 7+) on a Windows machine.
3. Import a module for ad-hoc testing:
   ```powershell
   Import-Module .\modules\BlueShield.Diagnostics.psm1 -Force
   Get-BSSystemSnapshot
   ```

## Coding conventions

- Functions are named `Verb-BSNoun` using approved PowerShell verbs
  (`Get`, `Invoke`, `Test`, `New`, `Read`, `Write`, `Export`, ...).
- Read-only collection lives in `BlueShield.Diagnostics.psm1`; anything that
  changes system state lives in `BlueShield.Remediation.psm1` and must be guarded
  by a confirmation prompt.
- Return structured objects (`[PSCustomObject]`) from collection functions so the
  reporting layer can consume them.
- Wrap external/CIM calls in `try/catch` and degrade gracefully.

## Adding a bugcheck code

Add an entry to `data/BugCheckCodes.json` keyed by the 8-digit hex code:

```json
"0x00000133": {
  "name": "DPC_WATCHDOG_VIOLATION",
  "description": "Short, plain-language explanation.",
  "causes": ["Most likely cause", "Another cause"],
  "fixes": ["First thing to try", "Next step"]
}
```

`Resolve-BSBugCheck` picks it up automatically. Please keep names and codes
accurate (cross-check against Microsoft's bug check reference).

## Tests

Pester tests live in `tests/`. Run them with:

```powershell
Invoke-Pester -Path .\tests
```

Please add or update tests when you change behaviour. CI runs PSScriptAnalyzer
and Pester on every push and pull request.

## Pull requests

1. Create a feature branch.
2. Make focused changes with clear commit messages.
3. Ensure `Invoke-Pester` passes and PSScriptAnalyzer shows no new errors.
4. Update `CHANGELOG.md` under an "Unreleased" heading.
5. Open the PR with a short description of the what and why.
