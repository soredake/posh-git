# posh-git-fork

A fork of [dahlbyk/posh-git](https://github.com/dahlbyk/posh-git) maintained by [soredake](https://github.com/soredake), published on the PowerShell Gallery as `posh-git-fork`.

[![PowerShell Gallery][psgallery-img]][psgallery-site]

Table of contents:

- [Overview](#overview)
- [Fork features](#fork-features)
- [Versions](#versions)
- [Installation](#installation)
- [Using posh-git](#using-posh-git)
- [Git status summary information](#git-status-summary-information)
- [Customization variables](#customization-variables)
- [Customizing the posh-git prompt](#customizing-the-posh-git-prompt)
- [Based on work by](#based-on-work-by)

## Overview

posh-git is a PowerShell module that integrates Git and PowerShell by providing Git status summary information that
can be displayed in the PowerShell prompt, e.g.:

![C:\Users\Keith\GitHub\posh-git [main ≡ +0 ~1 -0 | +0 ~1 -0 !]> ][prompt-def-long]

posh-git also provides tab completion support for common git commands, branch names, paths and more.
For example, with posh-git, PowerShell can tab complete git commands like `checkout` by typing `git ch` and pressing
the <kbd>tab</kbd> key. That will tab complete to `git checkout` and if you keep pressing <kbd>tab</kbd>, it will
cycle through other command matches such as `cherry` and `cherry-pick`. You can also tab complete remote names and
branch names e.g.: `git pull or<tab> ma<tab>` tab completes to `git pull origin main`.

## Fork features

This fork ([soredake/posh-git-fork](https://github.com/soredake/posh-git-fork)) adds performance, correctness and completion
improvements on top of [dahlbyk/posh-git](https://github.com/dahlbyk/posh-git). Everything below works on both Windows
PowerShell 5.1 and PowerShell Core (6+), and the implementation uses modern Git features when the installed Git
supports them.

### Faster status and prompt

- The status is read with `git status --porcelain=v2 --branch` instead of the human-readable `--short` format. The
  machine-readable format has a fixed field order and does not quote paths, so every line is parsed without a regular
  expression, and the branch, its upstream and the ahead/behind counts come from the status headers instead of extra
  Git calls. This makes the prompt about twice as fast in repositories with many changed files, and it reads branch
  names with spaces or other special characters correctly (#314).
- Branch names are read with `git branch --format=%(refname:short)` instead of parsing the decorated output of
  `git branch`, so the names are correct regardless of `color.branch` and similar settings (#314).
- The stash count is read from the reflog of `refs/stash` with `git log -g` instead of running `git stash list`, which
  is not a Git command but a script that itself runs `git log` (#459).
- Git is allowed to refresh the index when it computes the status (`$GitPromptSettings.AutoRefreshIndex`, enabled by
  default). Without that refresh Git has to compare the content of every file with the content in the index on every
  call, which is very slow for repositories that contain large files processed by a clean filter (e.g. Git LFS). When
  another Git process holds the index lock, the status is retried with `--no-optional-locks` (#958).
- `$GitPromptSettings.EnableBackgroundStatus` computes the status in a background process and keeps showing the last
  known status while the next one is computed, so the prompt does not wait for a slow repository (it waits at most
  `BackgroundStatusTimeout`). The branch is always read from Git, so it is never out of date (#610).
  `$GitPromptSettings.BackgroundStatusTimeout` (default: 100 milliseconds) controls how long the prompt waits for the
  background status.
- The Git status cache is only an optimization: when the `GitStatusCachePoshClient` module is missing or the cache
  service returns an error, posh-git writes a warning once and reads the status from Git instead of failing or showing
  `CACHE ERROR` in the prompt (#749, #921).
- Cherry-pick and revert state is detected correctly with Git's newer reftable reference storage as well as with the
  classic files in `.git` (`CHERRY_PICK_HEAD`, `REVERT_HEAD`), and conflict state is tracked from the unmerged entries
  of the porcelain v2 status.

### Faster module import

- Importing the module no longer runs `git help -a`. The list of Git commands (and the `flow` extension) is completed
  lazily, when a command is completed for the first time (#826, #784).
- The values that posh-git would otherwise ask Git for can be supplied before the import through
  `$global:PoshGit_InitProps` (`DisablePoshGitPrompt`, `LocalGitVersion`, `LocalGitExtensions`), so that a slow or
  virus-scanned `git` does not delay the import (#948). See
  [Step 3: Speed up the import of the module](#step-3-speed-up-the-import-of-the-module).

### Tab completion

- File name completion (`git add <tab>`, `git checkout -- <tab>`, …) works even when no status is cached in
  `$global:GitStatus`, e.g. when another tool (oh-my-posh, starship) provides the prompt or before the first prompt
  has been rendered. The status is taken from the background computation when it is available and computed on demand
  otherwise, so completion offers the dirty files instead of every file in the repository, including `.git` (#974).
- `git flow` branch completion completes the branch name without the type prefix (`git flow release finish 1.2.0`
  refers to `release/1.2.0`), looks the prefix up the same way git flow does (local, global and then system config),
  and works on Windows PowerShell 5.1, where a missing prefix used to throw an `ArgumentNullException` (#969).
- `--rebase-merges` is offered by tab completion instead of the deprecated `--preserve-merges` (#872).
- `$GitTabSettings.EnableRemoteBranchCompletion` (default: `$true`) controls whether the branches of the remotes are
  completed, e.g. for `git checkout` and `git switch`. Disabling it also stops posh-git from asking Git for them, which
  makes completion faster in repositories with many remote branches (#998, #177).
- Branch lists use Git's `--format` output instead of parsing the decorated `git branch` output, so the completed
  names are the same on every Git configuration.

### Fixed issues

| Issue | What the fork does |
|-------|--------------------|
| [#974](https://github.com/dahlbyk/posh-git/issues/974) | File completion works without a cached status and no longer falls back to all files. |
| [#610](https://github.com/dahlbyk/posh-git/issues/610) | The status can be computed in the background (`EnableBackgroundStatus`). |
| [#872](https://github.com/dahlbyk/posh-git/issues/872) | Tab completion suggests `--rebase-merges` instead of the deprecated `--preserve-merges`. |
| [#749](https://github.com/dahlbyk/posh-git/issues/749) | The status cache is only used when `GitStatusCachePoshClient` is available; otherwise Git is used and the setting is documented. |
| [#921](https://github.com/dahlbyk/posh-git/issues/921) | A failing status cache falls back to Git instead of showing `CACHE ERROR`. |
| [#958](https://github.com/dahlbyk/posh-git/issues/958) | Git refreshes the index (`AutoRefreshIndex`), so Git LFS files are not filtered on every prompt; the background status helps further. |
| [#969](https://github.com/dahlbyk/posh-git/issues/969) | `git flow` branches are completed without the type prefix, with the prefix read the way git flow reads it. |
| [#998](https://github.com/dahlbyk/posh-git/issues/998) | `EnableRemoteBranchCompletion` disables remote branch completion and the Git calls it needs. |
| [#948](https://github.com/dahlbyk/posh-git/issues/948) | `$global:PoshGit_InitProps` lets you provide the Git version and extensions so the import does not run Git. |
| [#826](https://github.com/dahlbyk/posh-git/issues/826) | Importing the module no longer runs `git help -a`; the command list is completed lazily. |
| [#78](https://github.com/dahlbyk/posh-git/issues/78) | Faster status parsing, index refresh control and the background status keep the prompt responsive. |
| [#82](https://github.com/dahlbyk/posh-git/issues/82) | Faster import (lazy command list, optional init properties) and the background status. |
| [#423](https://github.com/dahlbyk/posh-git/issues/423) | The status cache is treated as an optimization and falls back to Git on errors; the background status keeps the prompt from waiting for a slow status. |
| [#314](https://github.com/dahlbyk/posh-git/issues/314) | The status is parsed without a regular expression per line (about twice as fast for 10,000 changed files) and can be computed in the background. |
| [#177](https://github.com/dahlbyk/posh-git/issues/177) | Remote branch names are completed from a format-based branch list, and remote branch completion can be disabled. |
| [#218](https://github.com/dahlbyk/posh-git/issues/218) | Importing the module no longer runs Git, which avoids the slow import that blocked the Visual Studio Package Manager Console. |
| [#882](https://github.com/dahlbyk/posh-git/issues/882) | The status is parsed faster and can be computed in the background, so the prompt does not wait for the repository; `EnableFileStatus = $false` leaves only the branch lookup. |
| [#50](https://github.com/dahlbyk/posh-git/issues/50) | Faster status parsing and the background status keep the prompt from waiting on large repositories. |
| [#459](https://github.com/dahlbyk/posh-git/issues/459) | The stash count is read from the `refs/stash` reflog instead of the slow `git stash list`. |
| [#21](https://github.com/dahlbyk/posh-git/issues/21) | Faster status parsing and the background status. |
| [#618](https://github.com/dahlbyk/posh-git/issues/618) | Faster status parsing and the background status. |
| [#784](https://github.com/dahlbyk/posh-git/issues/784) | The module import no longer runs Git, and `$global:PoshGit_InitProps` can remove the remaining Git calls. |

## Versions

### posh-git v1.0

| Windows (AppVeyor) | Linux/macOS (Travis) | Code Coverage Status |
|--------------------|----------------------|----------------------|
| [![master build status][av-master-img]][av-master-site] | [![master build status][tv-master-img]][tv-master-site] | [![master build coverage][cc-master-img]][cc-master-site] |

[README][main-readme] • [CHANGELOG][main-change]

- Supports Windows PowerShell 5.x
- Supports PowerShell Core 6+ on all platforms
- Supports [ANSI escape sequences][ansi-esc-code] for color customization
- Includes breaking changes from v0.x ([roadmap](https://github.com/dahlbyk/posh-git/issues/328))
  - **All SSH commands removed** from `posh-git` and moved into the new module [posh-sshell][posh-sshell-url]

#### Releases

- v1.1.0
  ( [README][v1.1-readme] • [CHANGELOG][v1.1-change] )
- v1.0.0
  ( [README][v1-readme] • [CHANGELOG][v1-change] )
- v1.0.0-beta5
  ( [README][v1b5-readme] • [CHANGELOG][v1b5-change] )
- v1.0.0-beta4
  ( [README][v1b4-readme] • [CHANGELOG][v1b4-change] )
- v1.0.0-beta3
  ( [README][v1b3-readme] • [CHANGELOG][v1b3-change] )
- v1.0.0-beta2
  ( [README][v1b2-readme] • [CHANGELOG][v1b2-change] )
- v1.0.0-beta1
  ( [README][v1b1-readme] • [CHANGELOG][v1b1-change] )

### posh-git v0.x

| Windows (AppVeyor) | Code Coverage Status |
|--------------------|----------------------|
| [![v0 build status][av-v0-img]][av-v0-site] | [![v0 build coverage][cc-v0-img]][cc-v0-site] |

[README][v0-readme] • [CHANGELOG][v0-change]

- Supports Windows PowerShell 3+
- Does not support PowerShell Core
- Avoids breaking changes, maintaining v0.x

#### Releases

- v0.7.3
  ( [README][v073-readme] • [CHANGELOG][v073-change] )
- v0.7.1
  ( [README][v071-readme] • [CHANGELOG][v071-change] )
- v0.7.0
  ( [README][v070-readme] • [CHANGELOG][v070-change] )

## Installation

These installation instructions, as well as the rest of this README, applies only to version 1.x of posh-git.
For v0.x installation instructions see this [README][v0-readme].

### Prerequisites

Before installing posh-git make sure the following prerequisites have been met.

1. Windows PowerShell 5.1 or PowerShell 7+ (PowerShell Core 6+ is also supported).
   You can get PowerShell 7+ for Windows, Linux or macOS from [here][pscore-install].
   Check your PowerShell version by executing `$PSVersionTable.PSVersion`.

2. On Windows, script execution policy must be set to either `RemoteSigned` or `Unrestricted`.
   Check the script execution policy setting by executing `Get-ExecutionPolicy`.
   If the policy is not set to one of the two required values, run PowerShell as Administrator and
   execute `Set-ExecutionPolicy RemoteSigned -Scope CurrentUser -Confirm`.

3. Git must be installed and available via the PATH environment variable.
   Check that `git` is accessible from PowerShell by executing `git --version` from PowerShell.
   If `git` is not recognized as the name of a command, verify that you have Git installed.
   If not, install Git from [https://git-scm.com](https://git-scm.com).
   If you have Git installed, make sure the path to git is in your PATH environment variable.

### Installing posh-git-fork via PowerShellGet on Linux, macOS and Windows

The fork is published on the [PowerShell Gallery][psgallery-v1] as `posh-git-fork` and can be installed using the built-in PowerShellGet module.

1. Start Windows PowerShell 5.x or PowerShell >= v6 (`pwsh`).

2. Execute one of the following two commands from an elevated PowerShell prompt,
   depending on whether (A) you've never installed posh-git-fork, or (B) you've already installed a previous version:

    ```powershell
    # (A) You've never installed posh-git-fork from the PowerShell Gallery
    PowerShellGet\Install-Module posh-git-fork -Scope CurrentUser -Force
    ```

    > **NOTE**: If you're asked to trust packages from the PowerShell Gallery, answer `yes` to continue installation of posh-git-fork

    OR

    ```powershell
    # (B) You've already installed a previous version of posh-git-fork from the PowerShell Gallery
    PowerShellGet\Update-Module posh-git-fork
    ```

### Installing upstream posh-git via Chocolatey

If you prefer to manage posh-git as a Windows package, you can use [Chocolatey](https://chocolatey.org) to install posh-git.
If you don't have Chocolatey, you can install it from the [Chocolatey Install page](https://chocolatey.org/install).
With Chocolatey installed, execute the following command to install posh-git:

```powershell
choco install poshgit
```

### Installing upstream posh-git via Scoop

Another popular package manager for Windows is [Scoop](https://scoop.sh/), which you can also use
 to install posh-git. With Scoop installed, execute these commands to install posh-git and import
 it into your profile:

```powershell
scoop bucket add extras
scoop install posh-git
Add-PoshGitToProfile
```

### Installing posh-git Manually

If you need to test/debug changes prior to contributing here, or would otherwise prefer to install posh-git without
the aid of a package manager, you can execute `Import-Module <path-to-src\posh-git-fork.psd1>`.  For example, if you
have git cloned posh-git to `~\git\posh-git` you can import this version of posh-git by executing
`Import-Module ~\git\posh-git\src\posh-git-fork.psd1`.

## Using posh-git

After you have installed posh-git, you need to configure your PowerShell session to use the posh-git module.

### Step 1: Import posh-git

The first step is to import the module into your PowerShell session which will enable git tab completion.
You can do this with the command `Import-Module posh-git-fork`.

### Step 2: Import posh-git from your PowerShell profile

You do not want to have to manually execute the `Import-Module` command every time you open a new PowerShell prompt.
Let's have PowerShell import this module for you in each new PowerShell session.
We can do this by either executing the command `Add-PoshGitToProfile` or by editing your PowerShell profile script and
adding the command `Import-Module posh-git-fork`.

If you want posh-git to be available in all your PowerShell hosts (console, ISE, etc) then execute
`Add-PoshGitToProfile -AllHosts`. This will add a line containing `Import-Module posh-git-fork` to the file
`$profile.CurrentUserAllHosts`.

If you want posh-git to be available in just the current host, then execute `Add-PoshGitToProfile`.
This will add the same command but to the file `$profile.CurrentUserCurrentHost`.

If you want posh-git to be available for all users on the system, start PowerShell as Administrator or
via sudo (`sudo pwsh`) on Linux/macOS then execute `Add-PoshGitToProfile -AllUsers -AllHosts`.
This will add the import command to `$profile.AllUsersAllHosts`.

If you want to configure posh-git for all users but only for the current host,
drop the `-AllHosts` parameter and the command will modify `$profile.AllUsersCurrentHost`.

If you'd prefer, you can manually edit the desired PowerShell profile script.
Open (or create) your profile script with the command `notepad $profile.CurrentUserAllHosts`.
In the profile script, add the following line:

```powershell
Import-Module posh-git-fork
```

Save the profile script, then close PowerShell and open a new PowerShell session.
Type `git fe` and then press <kbd>tab</kbd>. If posh-git has been imported, that command should tab complete to
`git fetch`.

If you want posh-git to detect your own aliases for git, then you *must* have set the alias *before* importing posh-git.
So if you have `Set-Alias g git` then ensure it is executed before `Import-Module posh-git-fork`, and `g checkout` will
complete as if you'd typed `git`.

### Step 3: Speed up the import of the module

Importing posh-git runs Git to find out its version and to find out whether it has the extensions that are used for the
tab completion. Running Git is not always fast, e.g. when the machine is scanned by a virus scanner or when Git is
looked up in a long `PATH`. The properties that posh-git needs can be provided before the module is imported, so that
Git does not have to be asked for them:

```powershell
$global:PoshGit_InitProps = @{
    # Do not install the prompt of posh-git, e.g. when another tool provides it.
    DisablePoshGitPrompt = $true

    # The version of Git, so that Git is not asked for it.
    LocalGitVersion = [System.Version]'2.39.2'

    # The extensions of Git, so that Git is not asked for them.
    LocalGitExtensions = @{ flow = $true }
}

Import-Module posh-git-fork
```

| Property | Description |
|----------|-------------|
| `DisablePoshGitPrompt` | When `$true`, the prompt function of posh-git is not installed. The other functions of posh-git are still available. |
| `LocalGitVersion` | The version of Git, e.g. `[System.Version]'2.39.2'`. Git is not asked for its version when it is provided. |
| `LocalGitExtensions` | The extensions of Git that are used for the tab completion, e.g. `@{ flow = $true }`. Git is not asked for them when they are provided. |

Note that the version of the Git distribution cannot be checked when `LocalGitVersion` is provided, so that the warning
about an unsupported Git distribution is not written then.

## Git status summary information

The Git status summary information provides a wealth of "Git status" information at a glance, all the time in your
prompt.

By default, the status summary has the following format:

    [{HEAD-name} S +A ~B -C !D | +E ~F -G !H W]

- `[` (`BeforeStatus`)
- `{HEAD-name}` is the current branch, or the SHA of a detached HEAD
  - Cyan means the branch matches its remote
  - Green means the branch is ahead of its remote (green light to push)
  - Red means the branch is behind its remote
  - Yellow means the branch is both ahead of and behind its remote
- `S` represents the branch status in relation to the remote (tracked origin) branch.

  Note: This status information reflects the state of the remote tracked branch after the last `git fetch/pull`
  of the remote. Execute `git fetch` to update to the latest on the default remote repo. If you have multiple remotes,
  execute `git fetch --all`.

  - `≡` = The local branch is at the same commit level as the remote branch (`BranchIdenticalStatus`)
  - `↑<num>` = The local branch is ahead of the remote branch by the specified number of commits; a `git push` is
    required to update the remote branch (`BranchAheadStatus`)
  - `↓<num>` = The local branch is behind the remote branch by the specified number of commits; a `git pull` is
    required to update the local branch (`BranchBehindStatus`)
  - `<a>↕<b>` = The local branch is both ahead of the remote branch by the specified number of commits (a) and behind
    by the specified number of commits (b); a rebase of the local branch is required before pushing local changes to
    the remote branch (`BranchBehindAndAheadStatus`).  NOTE: this status is only available if
    `$GitPromptSettings.BranchBehindAndAheadDisplay` is set to `Compact`.
  - `×` = The local branch is tracking a branch that is gone from the remote (`BranchGoneStatus`)
- `ABCD` represent the index; `|` (`DelimStatus`); `EFGH` represent the working directory
  - `+` = Added files
  - `~` = Modified files
  - `-` = Removed files
  - `!` = Conflicted files
  - As with `git status` output, index status is displayed in dark green and working directory status in dark red

- `W` represents the overall status of the working directory
  - `!` = There are unstaged changes in the working tree (`LocalWorkingStatusSymbol`)
  - `~` = There are uncommitted changes i.e. staged changes in the working tree waiting to be committed (`LocalStagedStatusSymbol`)
  - None = There are no unstaged or uncommitted changes to the working tree (`LocalDefaultStatusSymbol`)
- `]` (`AfterStatus`)

The symbols and surrounding text can be customized by the corresponding properties on `$GitPromptSettings`.

For example, a status of `[main ≡ +0 ~2 -1 | +1 ~1 -0]` corresponds to the following `git status`:

```powershell
# On branch main
#
# Changes to be committed:
#   (use "git reset HEAD <file>..." to unstage)
#
#        modified:   this-changed.txt
#        modified:   this-too.txt
#        deleted:    gone.ps1
#
# Changed but not updated:
#   (use "git add <file>..." to update what will be committed)
#   (use "git checkout -- <file>..." to discard changes in working directory)
#
#        modified:   not-staged.ps1
#
# Untracked files:
#   (use "git add <file>..." to include in what will be committed)
#
#        new.file
```

## Customization variables

posh-git adds variables to your session to let you customize it, including `$GitPromptSettings`, `$GitTabSettings`, and
`$TortoiseGitSettings`. For an example of how to configure your PowerShell profile script to import the posh-git
module and create a custom prompt function that displays git status info, see the
[Customizing Your PowerShell Prompt](#customizing-the-posh-git-prompt) section below.

Note on performance: Displaying file status in the git prompt for a very large repo can be prohibitively slow.
Rather than turn off file status entirely (`$GitPromptSettings.EnableFileStatus = $false`), you can disable it on a
repo-by-repo basis by adding individual repository paths to `$GitPromptSettings.RepositoriesInWhichToDisableFileStatus`.

### Computing the status in the background

`$GitPromptSettings.EnableBackgroundStatus` makes posh-git compute the status of the repository in a background
process instead of waiting for Git to compute it. This keeps the prompt responsive in repositories where computing
the status is slow, e.g. very large repositories or repositories that contain large files that have to be checked by
a clean filter like the one of Git LFS.

```powershell
$GitPromptSettings.EnableBackgroundStatus = $true
```

While the status is being computed, the prompt keeps showing the last known status. This means that changes to the
working tree can be shown one prompt later. The branch is always read from Git, so it is never out of date.

`$GitPromptSettings.BackgroundStatusTimeout` (default: 100 milliseconds) controls how long the prompt waits for the
background status before it falls back to the last known status. Increase the value if the status of your repositories
is usually computed quickly, decrease it if the prompt should never wait.

Note on performance: In a repository with a lot of changed files, the status takes a while to be computed, because
every changed file has to be read and parsed. Enable the background status in that case, so that the prompt does not
wait for the status.

### Using the Git status cache

`$GitPromptSettings.EnableFileStatusFromCache` controls whether posh-git asks the
[GitStatusCachePoshClient](https://github.com/cmarcusreid/git-status-cache) module for the status of the repository
instead of running `git status` itself. The cache can make the prompt a lot faster in large repositories.

| Value | Behavior |
|-------|----------|
| `$null` (default) | The cache is used when the `GitStatusCachePoshClient` module is loaded, otherwise the status is read from Git. |
| `$true` | The cache is used. If the module is not available, posh-git writes a warning and falls back to reading the status from Git. |
| `$false` | The cache is never used. The status is always read from Git. |

Note that `EnableFileStatusFromCache` is only used to obtain the *file* status. The branch information is always
read from Git.

If the cache is enabled but the cache service is not running, posh-git falls back to reading the status from Git
instead of showing `CACHE ERROR` in the prompt.

Note on performance: When posh-git asks Git for the status of the repository, Git normally refreshes the index, i.e.
it updates the cached information about the state of the files in the working tree. Without that refresh, Git has to
compare the content of the files with the content in the index on every call, which is very slow for repositories that
contain large files that are processed by a clean filter (e.g. Git LFS), because the filter has to process the whole
file every time. posh-git therefore lets Git refresh the index by default. Set `$GitPromptSettings.AutoRefreshIndex =
$false` if Git should not write the index, e.g. because another tool is using it at the same time.

### Tab completion of remote branches

`$GitTabSettings.EnableRemoteBranchCompletion` controls whether the branches of the remotes are offered when a branch
name is completed, e.g. for `git checkout` and `git switch`. It is enabled by default.

```powershell
$GitTabSettings.EnableRemoteBranchCompletion = $false
```

When it is disabled, only the local branches are completed. posh-git also does not ask Git for the remote branches
then, which makes the completion faster in repositories that have many of them.

## Customizing the posh-git prompt

When you import the posh-git module, it will replace PowerShell's default prompt function with a new prompt function.
The posh-git prompt function will display Git status summary information when the current directory is inside a Git
repository. posh-git will not replace the prompt function if it has detected that you have your own, customized prompt
function.

The prompt function provided by posh-git creates a prompt that looks like this:

![~\GitHub\posh-git [main ≡]> ][prompt-default]

You can customize the posh-git prompt function or define your own custom prompt function.
The rest of this section covers how to customize posh-git's prompt function using the global variable
`$GitPromptSettings`.

**If you'd like to make any of following changes permanent, i.e. available whenever you start PowerShell, put the
corresponding setting(s) in one of your profile scripts after the line that imports posh-git.**

For instance, you can customize the default prompt prefix to display a colored timestamp with these settings:

```text
$GitPromptSettings.DefaultPromptPrefix.Text = '$(Get-Date -f "MM-dd HH:mm:ss") '
$GitPromptSettings.DefaultPromptPrefix.ForegroundColor = [ConsoleColor]::Magenta
```

This will change the prompt to:

![02-18 13:45:19 ~\GitHub\posh-git [main ≡]> ][prompt-prefix]

If you would prefer not to have any path under your home directory abbreviated with `~`, use the following setting:

```text
$GitPromptSettings.DefaultPromptAbbreviateHomeDirectory = $false
```

This will change the prompt to:

![C:\Users\Keith\GitHub\posh-git [main ≡]> ][prompt-no-abbr]

If you would like to change the color of the path, you can use the following setting on Windows:

```text
$GitPromptSettings.DefaultPromptPath.ForegroundColor = 'Orange'
```

> Note: Setting the ForegroundColor to a color name, other than one of the standard ConsoleColor names, only works on Windows.
On Windows, posh-git uses the `[System.Drawing.ColorTranslator]::FromHtml(string colorName)` method to parse a color
name as an HTML color. For a complete list of HTML colors, see this [W3Schools page][w3c-colors].

If you are on Linux or macOS and desire an Orange path, you will need to specify the RGB value for Orange e.g.:

```text
$GitPromptSettings.DefaultPromptPath.ForegroundColor = 0xFFA500
```

This will change the prompt to:

![~\GitHub\posh-git [main]> ][prompt-path]

If you would like to make your prompt span two lines, with a newline after the Git status summary, use this setting:

```text
$GitPromptSettings.DefaultPromptBeforeSuffix.Text = '`n'
```

This will change the prompt to:

![~\GitHub\posh-git [main ≡]&#10;> ][prompt-two-line]

You can swap the order of the path and the Git status summary with the following setting:

```text
$GitPromptSettings.DefaultPromptWriteStatusFirst = $true
```

This will change the prompt to:

![[main ≡] ~\GitHub\posh-git> ][prompt-swap]

Finally, you can combine these settings to customize the posh-git prompt fairly significantly.
In the `DefaultPromptSuffix` field below, we are prepending the PowerShell history id number before the prompt
char `>` e.g.:

```text
$GitPromptSettings.DefaultPromptWriteStatusFirst = $true
$GitPromptSettings.DefaultPromptBeforeSuffix.Text = '`n$([DateTime]::now.ToString("MM-dd HH:mm:ss"))'
$GitPromptSettings.DefaultPromptBeforeSuffix.ForegroundColor = 0x808080
$GitPromptSettings.DefaultPromptSuffix = ' $((Get-History -Count 1).id + 1)$(">" * ($nestedPromptLevel + 1)) '
```

This will change the prompt to:

![[main ≡] ~\GitHub\posh-git&#10;02-18 14:04:35 38> ][prompt-custom]

Finally, the path portion of the prompt can be contained within delimiters.
For instance, if you would like the containing characters to be red, curly braces, the following settings can be used:

```powershell
$GitPromptSettings.BeforePath = '{'
$GitPromptSettings.AfterPath = '}'
$GitPromptSettings.BeforePath.ForegroundColor = 'Red'
$GitPromptSettings.AfterPath.ForegroundColor = 'Red'
```

With these additional values, the previous prompt would become

![[main ≡] {~\GitHub\posh-git}&#10;02-18 14:04:35 38> ][prompt-custom-wpathdelim]

### Prompt Layouts

For reference, the following layouts show the relative position of the various parts of the posh-git prompt.
Note that `<>` denotes parts of the prompt that may not appear depending on the status of settings and whether or not
the current dir is in a Git repository.
To simplify the layout, `DP` is being used as an abbreviation for `DefaultPrompt` settings.

Default prompt layout:

```text
{DPPrefix}{BeforePath}{DPPath}{AfterPath}{PathStatusSeparator}<{BeforeStatus}{Status}{AfterStatus}>{DPBeforeSuffix}<{DPDebug}><{DPTimingFormat}>{DPSuffix}
```

Prompt layout when DefaultPromptWriteStatusFirst is set to $true:

```text
{DPPrefix}<{BeforeStatus}{Status}{AfterStatus}>{PathStatusSeparator}{BeforePath}{DPPath}{AfterPath}{DPBeforeSuffix}<{DPDebug}><{DPTimingFormat}>{DPSuffix}
```

### Displaying Error Information

If you want to display the error status of the last command, you can use the values stored in the `$global:GitPromptValues`
object which includes the value of `$LastExitCode` and `$?` (represented by the property `DollarQuestion`). Here is
a prompt customization that displays a Red exit code value when `$LastExitCode` is non-zero or a Red `!` if `$?`
is `$false`:

```powershell
function global:PromptWriteErrorInfo() {
    if ($global:GitPromptValues.DollarQuestion) { return }

    if ($global:GitPromptValues.LastExitCode) {
        "`e[31m(" + $global:GitPromptValues.LastExitCode + ") `e[0m"
    }
    else {
        "`e[31m! `e[0m"
    }
}

$global:GitPromptSettings.DefaultPromptBeforeSuffix.Text = '`n$(PromptWriteErrorInfo)$([DateTime]::now.ToString("MM-dd HH:mm:ss"))'
```

When a PowerShell command fails, this is the prompt you will see:

![~\GitHub\posh-git [main ≡]&#10;! 07-01 22:36:31> ][prompt-error1]

When an external application returns a non-zero exit code, 1 in this case, you will see the exit code in the prompt:

![~\GitHub\posh-git [main ≡]&#10;(1) 07-01 22:32:28> ][prompt-error2]

Note that until you run an external application that sets `$LASTEXITCODE` to zero or you manually set the variable to
0, you will see the exit code for any error.  In addition to `LastExitCode` and `DollarQuestion`,
`$global:GitPromptValues` also has `IsAdmin` and `LastPrompt` properties.  The `LastPrompt` property contains the ANSI
escaped string that was used for the last prompt. This can be useful for debugging your prompt display particularly
when using ANSI/VT sequences.

### $GitPromptScriptBlock

If you require even more customization than `$GitPromptSettings` provides, you can create your own prompt
function to show whatever information you want.
See the [Customizing Your PowerShell Prompt][wiki-custom-prompt] wiki page for details.

However, if you need a custom prompt just to perform some non-prompt logic, you can still use posh-git's
prompt function to write out the prompt string.  This can be done with the `$GitPromptScriptBlock` variable as shown
below e.g.:

```powershell
# my profile.ps1
function prompt {
    # Your non-prompt logic here

    # Have posh-git display its default prompt
    & $GitPromptScriptBlock
}
```

And if you'd like to write prompt text before and/or after the posh-git prompt,
you can use posh-git's `Write-Prompt` command as shown below:

```powershell
# my profile.ps1
function prompt {
    # Your non-prompt logic here
    $prompt = Write-Prompt "Text before posh-git prompt " -ForegroundColor ([ConsoleColor]::Green)
    $prompt += & $GitPromptScriptBlock
    $prompt += Write-Prompt "Text after posh-git prompt" -ForegroundColor ([ConsoleColor]::Magenta)
    if ($prompt) { "$prompt " } else { " " }
}
```

## Releasing

Releases are published to the [PowerShell Gallery][psgallery] from a Git tag, using
[`scripts/Publish-ModuleRelease.ps1`](scripts/Publish-ModuleRelease.ps1) and the
[`publish`](.github/workflows/publish.yml) workflow.

1. Bump `ModuleVersion` in `src/posh-git-fork.psd1` and add a `CHANGELOG.md` section.
1. Commit and push.
1. Tag the commit `v<ModuleVersion>` with the changelog section as its message,
   then push the tag:

   ```powershell
   git tag -a v1.2.0 -m (./scripts/Publish-ModuleRelease.ps1 -Version 1.2.0 -ShowReleaseNotes | Out-String)
   git push origin v1.2.0
   ```

The tag decides the published version: `v1.2.0` publishes `1.2.0` and
`v1.2.0-beta1` publishes that prerelease, so `Prerelease = 'alpha'` stays in the
manifest as the local-clone marker instead of describing a release. The tag's base
version must match `ModuleVersion`, and PowerShellGet only supports a prerelease suffix
on a three-part version.
The workflow runs the release script twice. The `validate` job stages the module and
runs the PSScriptAnalyzer and Pester gates with `-WhatIf`; it needs no secret. The
`publish` job then uploads with `-SkipTests` and runs only after `validate` passes, using
the `PSGALLERY_API_KEY` secret with no manual approval step. On a tag push, a `release`
job also creates a GitHub Release whose notes are the same `CHANGELOG.md` section.

The script refuses to publish when the tag and the manifest version disagree, when
`CHANGELOG.md` has no section for the version, when PSScriptAnalyzer reports an issue,
or when a test fails. It copies `src/` to a staging directory, pins the release version,
removes or replaces the `Prerelease` marker, and publishes the staged copy, so the
manifest in the repository keeps working for local clones. It publishes with
`Publish-PSResource` when the repository is registered with PSResourceGet and falls back
to `Publish-Module` otherwise. Pass `-Version` to override the version, `-WhatIf` to
stage and validate without uploading, `-ShowReleaseNotes` to print the changelog
section, and `-SkipTests` to reuse gates that already passed.

The workflow needs a `PSGALLERY_API_KEY` repository secret holding a
[PowerShell Gallery API key][psgallery-api] for the account that owns the
`posh-git-fork` name. Publishing under a name already owned by another account fails.

To publish locally:

```powershell
./scripts/Publish-ModuleRelease.ps1 -NuGetApiKey $env:PSGALLERY_API_KEY -Version 1.2.0
```

## Based on work by

- Keith Dahlby,   http://solutionizing.net/
- Mark Embling,   http://www.markembling.info/
- Jeremy Skinner, http://www.jeremyskinner.co.uk/

[av-master-site]:  https://ci.appveyor.com/project/dahlbyk/posh-git/branch/master
[av-master-img]:   https://ci.appveyor.com/api/projects/status/eb8erd5afaa01w80/branch/master?svg=true&pendingText=master%20%E2%80%A3%20pending&failingText=master%20%E2%80%A3%20failing&passingText=master%20%E2%80%A3%20passing
[av-v0-img]:       https://ci.appveyor.com/api/projects/status/eb8erd5afaa01w80/branch/v0?svg=true&pendingText=v0%20%E2%80%A3%20pending&failingText=v0%20%E2%80%A3%20failing&passingText=v0%20%E2%80%A3%20passing
[av-v0-site]:      https://ci.appveyor.com/project/dahlbyk/posh-git/branch/v0

[tv-master-img]:   https://travis-ci.org/dahlbyk/posh-git.svg?branch=master
[tv-master-site]:  https://travis-ci.org/dahlbyk/posh-git

[cc-master-img]:   https://coveralls.io/repos/github/dahlbyk/posh-git/badge.svg?branch=master
[cc-master-site]:  https://coveralls.io/github/dahlbyk/posh-git?branch=master
[cc-v0-img]:       https://coveralls.io/repos/github/dahlbyk/posh-git/badge.svg?branch=v0
[cc-v0-site]:      https://coveralls.io/github/dahlbyk/posh-git?branch=v0

[ansi-esc-code]:   https://en.wikipedia.org/wiki/ANSI_escape_code
[console-vt-seq]:  https://docs.microsoft.com/en-us/windows/console/console-virtual-terminal-sequences
[gitter-img]:      https://badges.gitter.im/dahlbyk/posh-git.svg
[gitter]:          https://gitter.im/dahlbyk/posh-git?utm_source=badge&utm_medium=badge&utm_campaign=pr-badge&utm_content=badge
[pscore-install]:  https://github.com/PowerShell/PowerShell#get-powershell

[choco-img]:       https://img.shields.io/chocolatey/dt/poshgit.svg
[choco-site]:      https://chocolatey.org/packages/poshgit/
[psgallery-img]:   https://img.shields.io/powershellgallery/dt/posh-git-fork.svg
[psgallery-site]:  https://www.powershellgallery.com/packages/posh-git-fork
[psgallery-v1]:    https://www.powershellgallery.com/packages/posh-git-fork
[w3c-colors]:      https://www.w3schools.com/colors/colors_names.asp

[posh-sshell-url]: https://github.com/dahlbyk/posh-sshell

[prompt-def-long]: https://github.com/soredake/posh-git-fork/wiki/images/PromptDefaultLong.png   "~\GitHub\posh-git [main ≡ +0 ~1 -0 | +0 ~1 -0 !]> "
[prompt-default]:  https://github.com/soredake/posh-git-fork/wiki/images/PromptDefault.png       "~\GitHub\posh-git [main ≡]> "
[prompt-prefix]:   https://github.com/soredake/posh-git-fork/wiki/images/PromptPrefix.png        "02-18 13:45:19 ~\GitHub\posh-git [main ≡]>"
[prompt-no-abbr]:  https://github.com/soredake/posh-git-fork/wiki/images/PromptNoAbbrevHome.png  "C:\Users\Keith\GitHub\posh-git [main ≡]> "
[prompt-path]:     https://github.com/soredake/posh-git-fork/wiki/images/PromptOrangePath.png    "~\GitHub\posh-git [main ≡]> "
[prompt-swap]:     https://github.com/soredake/posh-git-fork/wiki/images/PromptStatusFirst.png   "[main ≡] ~\GitHub\posh-git> "
[prompt-two-line]: https://github.com/soredake/posh-git-fork/wiki/images/PromptTwoLine.png       "~\GitHub\posh-git [main ≡]&#10;> "
[prompt-custom]:   https://github.com/soredake/posh-git-fork/wiki/images/PromptCustom.png        "[main ≡] ~\GitHub\posh-git&#10;02-18 14:04:35 38> "
[prompt-custom-wpathdelim]:   https://github.com/soredake/posh-git-fork/wiki/images/PromptCustomDelim.png        "[main ≡] {~\GitHub\posh-git}&#10;02-18 14:04:35 38> "
[prompt-error1]:   https://github.com/soredake/posh-git-fork/wiki/images/PromptError1.png        "~\GitHub\posh-git [main ≡]&#10;! 07-01 22:36:31> "
[prompt-error2]:   https://github.com/soredake/posh-git-fork/wiki/images/PromptError2.png        "~\GitHub\posh-git [main ≡]&#10;(1) 07-01 22:32:28> "

[v0-change]:       https://github.com/soredake/posh-git-fork/blob/v0/CHANGELOG.md
[v0-readme]:       https://github.com/soredake/posh-git-fork/blob/v0/README.md

[v070-change]:     https://github.com/soredake/posh-git-fork/blob/v0.7.0/CHANGELOG.md
[v070-readme]:     https://github.com/soredake/posh-git-fork/blob/v0.7.0/README.md

[v071-change]:     https://github.com/soredake/posh-git-fork/blob/v0.7.1/CHANGELOG.md
[v071-readme]:     https://github.com/soredake/posh-git-fork/blob/v0.7.1/README.md

[v073-change]:     https://github.com/soredake/posh-git-fork/blob/v0.7.3/CHANGELOG.md
[v073-readme]:     https://github.com/soredake/posh-git-fork/blob/v0.7.3/README.md

[main-change]:       https://github.com/soredake/posh-git-fork/blob/master/CHANGELOG.md
[main-readme]:       https://github.com/soredake/posh-git-fork/blob/master/README.md

[v1b1-change]:     https://github.com/soredake/posh-git-fork/blob/v1.0.0-beta1/CHANGELOG.md
[v1b1-readme]:     https://github.com/soredake/posh-git-fork/blob/v1.0.0-beta1/README.md

[v1b2-change]:     https://github.com/soredake/posh-git-fork/blob/v1.0.0-beta2/CHANGELOG.md
[v1b2-readme]:     https://github.com/soredake/posh-git-fork/blob/v1.0.0-beta2/README.md

[v1b3-change]:     https://github.com/soredake/posh-git-fork/blob/v1.0.0-beta3/CHANGELOG.md
[v1b3-readme]:     https://github.com/soredake/posh-git-fork/blob/v1.0.0-beta3/README.md

[v1b4-change]:     https://github.com/soredake/posh-git-fork/blob/v1.0.0-beta4/CHANGELOG.md
[v1b4-readme]:     https://github.com/soredake/posh-git-fork/blob/v1.0.0-beta4/README.md

[v1b5-change]:     https://github.com/soredake/posh-git-fork/blob/v1.0.0-beta5/CHANGELOG.md
[v1b5-readme]:     https://github.com/soredake/posh-git-fork/blob/v1.0.0-beta5/README.md

[v1-change]:       https://github.com/soredake/posh-git-fork/blob/v1.0.0/CHANGELOG.md
[v1-readme]:       https://github.com/soredake/posh-git-fork/blob/v1.0.0/README.md

[v1.1-change]:       https://github.com/soredake/posh-git-fork/blob/v1.1.0/CHANGELOG.md
[v1.1-readme]:       https://github.com/soredake/posh-git-fork/blob/v1.1.0/README.md

[wiki-custom-prompt]: https://github.com/soredake/posh-git-fork/wiki/Customizing-Your-PowerShell-Prompt
[psgallery]:       https://www.powershellgallery.com/
[psgallery-api]:   https://www.powershellgallery.com/account/apikeys
