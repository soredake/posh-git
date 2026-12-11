# Agent notes (posh-git)

## Scope / layout
- PowerShell module (fork of dahlbyk/posh-git). Active development is on `dev`.
- `src/` = module source (`posh-git.psm1` loader, feature scripts, `posh-git.psd1` manifest). `test/` = Pester tests (`*.Tests.ps1`, helpers in `test/Shared.ps1`). `README.md`/`CHANGELOG.md` document behavior.
- Do not commit local `scratch/` directories or temporary debug artifacts.

## Local validation
- Tests (Pester 5.x, from repo root):
  - `Import-Module Pester -RequiredVersion 5.7.1 -Force; Invoke-Pester -Path test -Output Detailed`
- Targeted test example:
  - `Import-Module Pester -RequiredVersion 5.7.1 -Force; Invoke-Pester -Path test/GitParamTabExpansionVsts.Tests.ps1 -Output Detailed`
- Lint:
  - `Invoke-ScriptAnalyzer -Path src -Settings PSScriptAnalyzerSettings.psd1 -Severity Error,Warning`
  - Note: some cross-file "unused variable" warnings in `src/GitParamTabExpansion.ps1` are expected because those variables are consumed by `src/GitTabExpansion.ps1`.

## Compatibility / behavior
- Support Windows PowerShell 5.x and PowerShell 7+ (`pwsh`); CI runs both (`.github/workflows/powershell.yml`, `.github/workflows/pwsh.yml`).
- Preserve exported/public behavior (prompt, `Get-GitStatus`, tab expansion) unless fixing a bug; add/update tests with behavior changes.
- Tests create temporary git repos; keep them isolated and clean up temp repos.
