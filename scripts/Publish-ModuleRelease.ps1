#Requires -Version 5.1
<#
.SYNOPSIS
    Stages, validates and publishes the posh-git-fork module to a PowerShell repository.

.DESCRIPTION
    Copies src/ to a staging directory, pins the manifest version, removes the
    local-only Prerelease tag (or sets the one taken from -Version), refuses to
    publish without a matching CHANGELOG.md section, runs the PSScriptAnalyzer
    and Pester gates from this repository, then publishes the staged copy.

    The published version comes from, in order: the v* tag that triggered the
    build, -Version, or src/posh-git-fork.psd1. Publishing only ever reads from the
    staged copy, so src/posh-git-fork.psd1 keeps Prerelease = 'alpha' for local use.

    Use -WhatIf to stage and validate without uploading anything.

.PARAMETER NuGetApiKey
    API key for the target repository. Required unless -WhatIf is used.

.PARAMETER Repository
    Repository to publish to. Defaults to PSGallery. Any repository registered
    with Register-PSRepository can be used, including a local file share.

.PARAMETER Version
    Version to publish, e.g. 1.2.0 or 1.2.0-beta1. Defaults to the version
    taken from a v* tag when the script runs in a release build, otherwise to
    src/posh-git-fork.psd1.

.PARAMETER ShowReleaseNotes
    Print the CHANGELOG.md section for the release version and exit. Use it as
    the annotated tag message so the tag page carries the release notes:

    git tag -a v1.2.0 -m (./scripts/Publish-ModuleRelease.ps1 -Version 1.2.0 -ShowReleaseNotes | Out-String)

.PARAMETER StagingPath
    Directory to stage the module in. Defaults to a new folder under the
    temporary directory.

.PARAMETER SkipTests
    Skip the PSScriptAnalyzer and Pester gates. Intended for rerunning a
    publish whose gates already passed.

.PARAMETER UsePowerShellGet
    Publish with Publish-Module instead of Publish-PSResource even when the
    repository is registered with PSResourceGet.

.PARAMETER AllowDirtyWorkTree
    Allow publishing with uncommitted changes to tracked files. Refused by
    default so the gallery never receives code that is not in a commit.

.PARAMETER KeepStaging
    Leave the staged module on disk after a successful publish.

.EXAMPLE
    ./scripts/Publish-ModuleRelease.ps1 -NuGetApiKey $env:PSGALLERY_API_KEY -WhatIf

    Stage and validate the current manifest version without uploading.

.EXAMPLE
    ./scripts/Publish-ModuleRelease.ps1 -NuGetApiKey $env:PSGALLERY_API_KEY -Version 1.2.0

    Publish version 1.2.0 from this checkout.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string] $NuGetApiKey,

    [string] $Repository = 'PSGallery',

    [string] $Version,

    [string] $StagingPath,

    [switch] $SkipTests,

    [switch] $UsePowerShellGet,

    [switch] $AllowDirtyWorkTree,

    [switch] $ShowReleaseNotes,

    [switch] $KeepStaging
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# -WhatIf gates only the upload. Keep staging, validation and the test gates real
# by stopping the common WhatIf preference from skipping the file operations below;
# $PSCmdlet.ShouldProcess still honours the switch when it is bound.
$WhatIfPreference = $false

function Write-Step {
    param([Parameter(Mandatory = $true)] [string] $Message)

    # Progress goes to the host stream so command substitution (e.g.
    # -ShowReleaseNotes piped into a tag message) receives data only.
    Write-Host "==> $Message"
}

function ConvertTo-ReleaseVersion {
    param([Parameter(Mandatory = $true)] [string] $Value)

    $pattern = '^(?<Base>\d+(?:\.\d+){1,3})(?:-(?<Prerelease>[0-9A-Za-z]+))?$'
    $match = [regex]::Match($Value.Trim(), $pattern)
    if (-not $match.Success) {
        throw "Invalid version '$Value'. Expected <major>.<minor>[.<build>[.<revision>]][-<prerelease>], e.g. 1.2.0 or 1.2.0-beta1."
    }

    @{
        BaseVersion = $match.Groups['Base'].Value
        Prerelease  = $match.Groups['Prerelease'].Value
        FullVersion = if ($match.Groups['Prerelease'].Success) {
            "$($match.Groups['Base'].Value)-$($match.Groups['Prerelease'].Value)"
        }
        else {
            $match.Groups['Base'].Value
        }
    }
}

function Get-ChangeLogSection {
    param(
        [Parameter(Mandatory = $true)] [string] $Path,
        [Parameter(Mandatory = $true)] [string] $ReleaseVersion
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }

    # Entries are "## 1.1.0 - March 31, 2022" or "## [1.1.0] - 2022-03-31".
    $heading = '^##\s+\[?' + [regex]::Escape($ReleaseVersion) + '\]?(?:\s|$)'
    $lines = @(Get-Content -LiteralPath $Path)
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match $heading) {
            $start = $i
            break
        }
    }
    if ($start -lt 0) {
        return $null
    }

    $section = New-Object System.Collections.Generic.List[string]
    for ($i = $start + 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^##\s+\S') {
            break
        }
        $section.Add($lines[$i])
    }
    return $section -join "`n"
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$sourcePath = Join-Path $repoRoot 'src'
$sourceManifestPath = Join-Path $sourcePath 'posh-git-fork.psd1'
$manifestFileName = Split-Path -Leaf $sourceManifestPath
$analyzerSettings = Join-Path $repoRoot 'PSScriptAnalyzerSettings.psd1'
$testPath = Join-Path $repoRoot 'test'

if (-not (Test-Path -LiteralPath $sourceManifestPath)) {
    throw "Module manifest not found at '$sourceManifestPath'."
}

if (-not $ShowReleaseNotes -and -not $AllowDirtyWorkTree -and (Get-Command git -ErrorAction SilentlyContinue)) {
    $dirty = & git -C $repoRoot status --porcelain --untracked-files=no 2>$null
    if ($LASTEXITCODE -eq 0 -and $dirty) {
        throw "Working tree has uncommitted changes. Commit them, or pass -AllowDirtyWorkTree to publish anyway.`n$($dirty -join [Environment]::NewLine)"
    }
}

Write-Step "Reading module metadata from src/posh-git-fork.psd1"
$sourceManifest = Test-ModuleManifest -Path $sourceManifestPath
$moduleName = $sourceManifest.Name
$psData = if ($sourceManifest.PrivateData) { $sourceManifest.PrivateData['PSData'] } else { $null }
$manifestPrerelease = if ($psData) { $psData['Prerelease'] } else { $null }

# The tag that triggered a release build is authoritative: it decides the
# published version and must agree with the manifest.
$tagVersion = ''
$tagRef = [Environment]::GetEnvironmentVariable('GITHUB_REF', 'Process')
if ($tagRef -like 'refs/tags/v*') {
    $tagVersion = $tagRef -replace '^refs/tags/v', ''
}
if ($tagVersion) {
    $tagBase = $tagVersion -replace '-.*$', ''
    if ($tagBase -ne $sourceManifest.Version.ToString()) {
        throw "Tag v$tagVersion does not match ModuleVersion $($sourceManifest.Version) in src/posh-git-fork.psd1. Bump ModuleVersion and CHANGELOG.md, then re-tag."
    }
    if ($Version -and $Version -ne $tagVersion) {
        throw "Tag v$tagVersion and -Version $Version disagree."
    }
    $Version = $tagVersion
}

$requestedVersion = if ($Version) {
    $Version
}
elseif ($manifestPrerelease) {
    "$($sourceManifest.Version)-$manifestPrerelease"
}
else {
    $sourceManifest.Version.ToString()
}
$release = ConvertTo-ReleaseVersion -Value $requestedVersion

if ($release.Prerelease -and $release.Prerelease -notmatch '^[0-9A-Za-z]+$') {
    throw "Prerelease '$($release.Prerelease)' contains characters PowerShellGet rejects; use letters and digits only."
}

if ($release.Prerelease -and @($release.BaseVersion.Split('.')).Count -ne 3) {
    throw "PowerShellGet only supports a Prerelease tag on a three-part version, and '$($release.BaseVersion)' has $(@($release.BaseVersion.Split('.')).Count) parts. Publish '$($release.BaseVersion)' without a prerelease, or pass -Version 1.2.0-beta1."
}

# The changelog is the release-notes source: it becomes the annotated tag message
# and the run summary, and a release with no notes is refused.
$changeLogPath = Join-Path $repoRoot 'CHANGELOG.md'
$noteCandidates = @($release.FullVersion)
if ($release.Prerelease) {
    $noteCandidates += $release.BaseVersion
}
$baseParts = @($release.BaseVersion.Split('.'))
if ($baseParts.Count -gt 3) {
    # 1.1.0.1 takes its notes from the 1.1.0 entry.
    $noteCandidates += ($baseParts[0..2] -join '.')
}

$releaseNotes = $null
foreach ($candidate in $noteCandidates) {
    $releaseNotes = Get-ChangeLogSection -Path $changeLogPath -ReleaseVersion $candidate
    if ($releaseNotes) {
        break
    }
}

if ($ShowReleaseNotes) {
    if (-not $releaseNotes) {
        throw "CHANGELOG.md has no section for $($noteCandidates -join ', ') to use as release notes."
    }
    $releaseNotes
    return
}

if (-not $releaseNotes) {
    throw "CHANGELOG.md has no section for $($noteCandidates -join ', '). Add one before releasing; it becomes the release notes."
}

Write-Step "Preparing $moduleName $($release.FullVersion) for $Repository"

$stagingRoot = if ($StagingPath) {
    $StagingPath
}
else {
    Join-Path ([System.IO.Path]::GetTempPath()) ("posh-git-fork-publish-" + [guid]::NewGuid().ToString('N'))
}

# Publish-Module only accepts a folder whose name matches the module, so stage into
# <stagingRoot>/<moduleName> and publish that.
$moduleStagingPath = Join-Path $stagingRoot $moduleName

if (Test-Path -LiteralPath $stagingRoot) {
    Remove-Item -LiteralPath $stagingRoot -Recurse -Force
}
New-Item -ItemType Directory -Path $moduleStagingPath -Force | Out-Null

try {
    Copy-Item -Path (Join-Path $sourcePath '*') -Destination $moduleStagingPath -Recurse -Force

    $stagedManifestPath = Join-Path $moduleStagingPath $manifestFileName
    $manifestText = Get-Content -LiteralPath $stagedManifestPath -Raw
    $manifestText = $manifestText -replace "(?m)^\s*ModuleVersion\s*=\s*'.*?'", "ModuleVersion = '$($release.BaseVersion)'"

    if ($release.Prerelease) {
        $manifestText = $manifestText -replace "(?m)^\s*Prerelease\s*=\s*'.*?'", "Prerelease = '$($release.Prerelease)'"
    }
    else {
        $manifestText = $manifestText -replace "(?m)^\s*#?\s*Prerelease\s*=\s*'.*?'\r?\n", ''
    }

    Set-Content -LiteralPath $stagedManifestPath -Value $manifestText -Encoding UTF8 -NoNewline

    foreach ($requiredFile in "$moduleName.psm1", $manifestFileName) {
        if (-not (Test-Path -LiteralPath (Join-Path $moduleStagingPath $requiredFile))) {
            throw "Staged module is missing '$requiredFile'."
        }
    }

    Write-Step 'Validating staged manifest'
    $stagedManifest = Test-ModuleManifest -Path $stagedManifestPath
    if ($stagedManifest.Version.ToString() -ne $release.BaseVersion) {
        throw "Staged manifest reports version $($stagedManifest.Version) but $($release.BaseVersion) was requested."
    }

    $stagedPsData = if ($stagedManifest.PrivateData) { $stagedManifest.PrivateData['PSData'] } else { $null }
    $stagedPrerelease = if ($stagedPsData) { $stagedPsData['Prerelease'] } else { $null }
    $stagedPrereleaseText = if ($null -eq $stagedPrerelease) { '' } else { [string]$stagedPrerelease }
    if ($stagedPrereleaseText -ne $release.Prerelease) {
        throw "Staged manifest prerelease is '$stagedPrereleaseText' but '$($release.Prerelease)' was requested."
    }

    $exportDiff = Compare-Object -ReferenceObject @($sourceManifest.ExportedFunctions.Keys) -DifferenceObject @($stagedManifest.ExportedFunctions.Keys)
    if ($exportDiff) {
        $details = $exportDiff | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" }
        throw "Staged module exports differ from src/posh-git-fork.psd1:`n$($details -join [Environment]::NewLine)"
    }

    if (-not $SkipTests) {
        if (-not (Get-Command Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)) {
            throw 'PSScriptAnalyzer is required. Install it with: Install-Module PSScriptAnalyzer -Force'
        }

        Write-Step 'Running PSScriptAnalyzer against src/'
        $analyzerResults = @(Invoke-ScriptAnalyzer -Path $sourcePath -Settings $analyzerSettings -Recurse)
        if ($analyzerResults.Count -gt 0) {
            $summary = $analyzerResults | ForEach-Object {
                "$($_.ScriptName):$($_.Line) [$($_.Severity)] $($_.RuleName) - $($_.Message)"
            }
            throw "PSScriptAnalyzer reported $($analyzerResults.Count) issue(s); refusing to publish.`n$($summary -join [Environment]::NewLine)"
        }

        Write-Step 'Running Pester tests'
        $pester = Get-Module -ListAvailable -Name Pester |
            Where-Object { $_.Version -ge [version]'5.0.0' -and $_.Version -lt [version]'6.0.0' } |
            Sort-Object -Property Version -Descending |
            Select-Object -First 1
        if (-not $pester) {
            throw 'Pester 5.x is required. Install it with: Install-Module Pester -RequiredVersion 5.7.1 -Force'
        }

        Import-Module -Name Pester -RequiredVersion $pester.Version -Force

        # Pester runs the test scripts in this session state, and the suite relies on
        # the default strict mode and error preference of a plain shell.
        $savedErrorActionPreference = $ErrorActionPreference
        try {
            Set-StrictMode -Off
            $ErrorActionPreference = 'Continue'
            $testResult = Invoke-Pester -Path $testPath -Output Normal -PassThru
        }
        finally {
            $ErrorActionPreference = $savedErrorActionPreference
            Set-StrictMode -Version Latest
        }
        if ($testResult.FailedCount -gt 0) {
            throw "$($testResult.FailedCount) test(s) failed; refusing to publish."
        }
        Write-Step "Tests passed ($($testResult.PassedCount) passed, $($testResult.SkippedCount) skipped)"
    }
    else {
        Write-Warning 'Skipping PSScriptAnalyzer and Pester because -SkipTests was passed.'
    }

    if (-not $PSCmdlet.ShouldProcess("$moduleName $($release.FullVersion)", "Publish to '$Repository'")) {
        Write-Step "Would publish $moduleName $($release.FullVersion) from '$moduleStagingPath' to '$Repository'"
        return
    }

    if (-not $NuGetApiKey) {
        $NuGetApiKey = $env:PSGALLERY_API_KEY
    }
    if (-not $NuGetApiKey) {
        throw 'NuGetApiKey is required to publish. Pass -NuGetApiKey or set the PSGALLERY_API_KEY secret in the workflow.'
    }

    $resourceGetRepository = $false
    if (-not $UsePowerShellGet -and (Get-Command -Name Get-PSResourceRepository -ErrorAction SilentlyContinue)) {
        $resourceGetRepository = [bool](Get-PSResourceRepository -Name $Repository -ErrorAction SilentlyContinue)
    }

    if ($resourceGetRepository) {
        Write-Step "Publishing $moduleName $($release.FullVersion) to $Repository with Publish-PSResource"
        Publish-PSResource -Path $moduleStagingPath -Repository $Repository -ApiKey $NuGetApiKey -SkipDependenciesCheck
    }
    else {
        Write-Step "Publishing $moduleName $($release.FullVersion) to $Repository with Publish-Module"
        Publish-Module -Path $moduleStagingPath -Repository $Repository -NuGetApiKey $NuGetApiKey -Force
    }

    Write-Step "Published $moduleName $($release.FullVersion)"
}
finally {
    if ($KeepStaging) {
        Write-Output "Staged module kept at '$moduleStagingPath'."
    }
    elseif (Test-Path -LiteralPath $stagingRoot) {
        Remove-Item -LiteralPath $stagingRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
