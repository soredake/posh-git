# Agent notes (posh-git-fork)

## Scope / layout
- PowerShell module (fork of dahlbyk/posh-git), published on the PowerShell Gallery as `posh-git-fork`. Active development is on `dev`.
- `src/` = module source (`posh-git-fork.psm1` loader, feature scripts, `posh-git-fork.psd1` manifest). `test/` = Pester tests (`*.Tests.ps1`, helpers in `test/Shared.ps1`). `README.md`/`CHANGELOG.md` document behavior.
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
- The suite assumes a plain shell: running `Invoke-Pester` from a script that sets `Set-StrictMode -Version Latest` or `$ErrorActionPreference = 'Stop'` fails all 205 tests with missing `$SkipWindowTitleTests` / missing `prompt`. Reset both around the Pester call, as `scripts/Publish-ModuleRelease.ps1` does.

## Releasing
- `scripts/Publish-ModuleRelease.ps1` stages `src/`, pins the release version, and publishes it; `.github/workflows/publish.yml` runs it from a `v*` tag.
- The workflow gates in a `validate` job (no secrets) and uploads in a `publish` job that needs it and runs automatically using the repository secret `PSGALLERY_API_KEY`; there is no approval environment. The API key must own the published name `posh-git-fork`.
- `CHANGELOG.md` is the release-notes source: a release without a section for its version is refused, and `-ShowReleaseNotes` prints the section for the annotated tag message.
- The published version comes from the tag (`v1.2.0`, `v1.2.0-beta1`); `Prerelease = 'alpha'` in `src/posh-git-fork.psd1` is a local-clone marker and is not a release version.
- Prerelease tags require a three-part version — PowerShellGet rejects `1.1.0.1-alpha`.
- `Publish-Module` on PowerShellGet 2.2.5 writes polluted `PSIncludes_Function` tags for this module (4000+ chars); PSResourceGet's `Publish-PSResource` produces clean metadata, so it is preferred.

