<#
.SYNOPSIS
    Shared steps of the change workflow (docs/standards/change-workflow.md).

.DESCRIPTION
    A change script describes one change as a hashtable (work item, branch, title, files, evidence, result
    checks) and calls Invoke-Change. In branch mode a start script calls Start-Change first, the files of the
    change are written into the working copy on that branch, and Invoke-Change takes them from there
    (FromWorkingTree); otherwise they are copied from a staging folder. The module does the rest: work item state, baseline, staged files,
    evidence comment, signed commit, pull request, CI, review gate, the wait for the owner's merge, the
    deployment and the result comment. It never merges and never closes a work item.

    Runs on the owner's machine with PowerShell 7, az (signed in), gh (signed in) and git with commit signing.
    External commands go through Invoke-Az, Invoke-Gh, Invoke-Git and Invoke-BoardApi, so tests can mock them.
#>

Set-StrictMode -Version Latest

$script:Ctx = $null

# The Azure DevOps token stays inside the module and is never part of the context: the context is returned and
# shown on the console when a caller forgets | Out-Null, and Format-List or ConvertTo-Json would show any
# property of it.
$script:BoardToken = $null

# An Azure CLI access token lives about an hour; a change run can wait many hours for the owner's merge.
# The token is taken again when it is older than this, and once more when Azure DevOps answers with a
# sign-in page instead of JSON.
$script:TokenMaxAgeMinutes = 30
$script:TokenResource = '499b84ac-1321-427f-aa17-267ca6975798' # Azure DevOps

# --- Context -------------------------------------------------------------------

function Initialize-ChangeContext {
    <#
    .SYNOPSIS
        Sets the repository, board and site the module works with, and gets an Azure DevOps token.
    .OUTPUTS
        The context. It holds no token, so it is safe to show on the console.
    #>
    [CmdletBinding()]
    param(
        [string] $Repository = 'AlexeyGane/signallog',
        [string] $Organization = 'alexeygane',
        [string] $Project = 'SignalLog',
        [string] $SiteUrl = 'https://alexeygane.github.io/signallog',
        [string] $Staging,
        # For tests only: skips az
        [string] $Token
    )
    if (-not $Staging) { throw 'Staging is required: the folder with the scripts and evidence of the change.' }
    $fromAz = -not $Token
    if ($fromAz) { $Token = Get-AzDevOpsToken }
    $script:BoardToken = $Token
    $script:Ctx = [pscustomobject]@{
        Repository   = $Repository
        Owner        = $Repository.Split('/')[0]
        Name         = $Repository.Split('/')[1]
        Organization = $Organization
        Project      = $Project
        BaseUrl      = "https://dev.azure.com/$Organization/$Project"
        SiteUrl      = $SiteUrl.TrimEnd('/')
        Staging      = $Staging
        TokenFromAz  = $fromAz
        TokenTaken   = Get-Date
    }
    return $script:Ctx
}

function Get-AzDevOpsToken {
    $token = Invoke-Az @('account', 'get-access-token', '--resource', $script:TokenResource, '--query', 'accessToken', '--output', 'tsv')
    if (-not $token) { throw 'No Azure CLI token: run az login and start the script again.' }
    return ([string] @($token)[0]).Trim()
}

function Update-BoardToken {
    <# Takes a new Azure DevOps token from the Azure CLI. A token given for tests is never replaced. #>
    $ctx = Get-ChangeContext
    if (-not $ctx.TokenFromAz) { return $false }
    $script:BoardToken = Get-AzDevOpsToken
    $ctx.TokenTaken = Get-Date
    Write-Host '    ~ Azure DevOps token renewed' -ForegroundColor DarkGray
    return $true
}

function Get-ChangeContext {
    if (-not $script:Ctx) { throw 'Call Initialize-ChangeContext first.' }
    return $script:Ctx
}

function Get-BoardHeader {
    # Built for each request from the token inside the module, so the header never sits in the context
    if (-not $script:BoardToken) { return @{} }
    return @{ Authorization = "Bearer $script:BoardToken" }
}

function Write-ChangeStep([string] $Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-ChangeOk([string] $Text) { Write-Host "    + $Text" -ForegroundColor Green }
function Write-ChangeSkip([string] $Text) { Write-Host "    = $Text" -ForegroundColor DarkGray }

# --- External commands (mocked in tests) ----------------------------------------

function Invoke-Az([string[]] $Arguments) {
    $out = & az @Arguments
    if ($LASTEXITCODE -ne 0) { throw "az $($Arguments[0]) failed" }
    return $out
}

function Invoke-Gh {
    # Returns @{ ExitCode; Output }; the caller decides whether a non-zero exit code is an error
    param([string[]] $Arguments)
    $out = & gh @Arguments 2>$null
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

function Invoke-Git {
    param([string[]] $Arguments)
    $out = & git @Arguments 2>&1
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

function Invoke-Native {
    # dotnet and pwsh for the solution check; returns @{ ExitCode; Output }, the output is also shown
    param([Parameter(Mandatory)] [string] $FilePath, [string[]] $Arguments)
    $out = & $FilePath @Arguments 2>&1
    $code = $LASTEXITCODE
    $out | Out-Host
    return [pscustomobject]@{ ExitCode = $code; Output = $out }
}

function Invoke-BoardApi {
    param(
        [ValidateSet('Get', 'Post', 'Patch')] [string] $Method = 'Get',
        [Parameter(Mandatory)] [string] $Path,
        [object] $Body,
        [string] $ContentType = 'application/json; charset=utf-8',
        [string] $InFile
    )
    $ctx = Get-ChangeContext
    if ($ctx.TokenFromAz -and ((Get-Date) - $ctx.TokenTaken).TotalMinutes -ge $script:TokenMaxAgeMinutes) { Update-BoardToken | Out-Null }
    $uri = if ($Path -like 'https://*') { $Path } else { "$($ctx.BaseUrl)/_apis/$Path" }
    $request = @{ Method = $Method; Uri = $uri; Headers = (Get-BoardHeader); ContentType = $ContentType }
    if ($InFile) { $request.InFile = $InFile }
    elseif ($null -ne $Body) {
        $json = if ($Body -is [string]) { $Body } else { ConvertTo-Json -InputObject $Body -Depth 10 }
        $request.Body = [Text.Encoding]::UTF8.GetBytes($json)
    }
    $response = Invoke-BoardRequest -Request $request
    # With an expired or missing token Azure DevOps answers 203 with its sign-in page (HTML), not JSON
    if ($response -is [string] -and (Update-BoardToken)) {
        $request.Headers = Get-BoardHeader
        $response = Invoke-BoardRequest -Request $request
    }
    if ($response -is [string]) { throw "Azure DevOps answered $Method $uri with a page instead of JSON (expired or missing token?). Run az login and start the script again." }
    return $response
}

function Invoke-BoardRequest {
    # The only call to Invoke-RestMethod, so tests can replace the HTTP answer
    param([Parameter(Mandatory)] [hashtable] $Request)
    return Invoke-RestMethod @Request
}

# --- Pure helpers (tested) ------------------------------------------------------

function Expand-ChangeText {
    <# Replaces {id} (work item id) and other {name} placeholders. #>
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text, [Parameter(Mandatory)] [hashtable] $Values)
    foreach ($key in $Values.Keys) { $Text = $Text.Replace("{$key}", [string] $Values[$key]) }
    return $Text
}

function Get-StagedSourcePath {
    <# Repository path -> path in the staging tree; .github is staged as github (dot folders cannot be written there). #>
    param([Parameter(Mandatory)] [string] $Staging, [Parameter(Mandatory)] [string] $Path)
    $relative = $Path -replace '^\.github(?=/|$)', 'github'
    return Join-Path -Path (Join-Path -Path $Staging -ChildPath 'tree') -ChildPath $relative
}

function Resolve-CheckRun {
    <#
    .SYNOPSIS
        Reduces gh pr checks output (name, bucket) to one state per check name.
    .DESCRIPTION
        A run cancelled by a newer run of the same check does not count (the Azure Boards app edits the PR
        description right after creation, which starts a new run and cancels the old one). A check whose
        only runs are cancelled is still pending. Returns @{ State = pending|fail|pass; Summary; Failed }.
    #>
    param([AllowEmptyCollection()] [object[]] $Checks = @())
    $relevant = @($Checks | Where-Object { $_ })
    if ($relevant.Count -eq 0) { return [pscustomobject]@{ State = 'pending'; Summary = ''; Failed = @() } }
    $runs = foreach ($group in ($relevant | Group-Object -Property name)) {
        $live = @($group.Group | Where-Object { $_.bucket -ne 'cancel' })
        if ($live.Count -gt 0) { $live } else { [pscustomobject]@{ name = $group.Name; bucket = 'pending' } }
    }
    $runs = @($runs)
    $failed = @($runs | Where-Object { $_.bucket -eq 'fail' } | ForEach-Object { $_.name })
    $state = if ($failed.Count -gt 0) { 'fail' } elseif (@($runs | Where-Object { $_.bucket -eq 'pending' }).Count -gt 0) { 'pending' } else { 'pass' }
    $summary = ($runs | ForEach-Object { "$($_.name)=$($_.bucket)" }) -join ', '
    return [pscustomobject]@{ State = $state; Summary = $summary; Failed = $failed }
}

function ConvertFrom-RunList {
    <#
    .SYNOPSIS
        Parses "<id> <url>" lines from gh run list; returns the first run or $null.
    .DESCRIPTION
        An empty list must give $null, not a run with id "null" (the AB#19 deployment step failed that way).
    #>
    param([AllowNull()] [AllowEmptyCollection()] [object[]] $Lines)
    foreach ($line in @($Lines)) {
        if (-not $line) { continue }
        $parts = ([string] $line).Trim() -split '\s+', 2
        if ($parts.Count -eq 2 -and $parts[0] -match '^\d+$') { return [pscustomobject]@{ Id = [long] $parts[0]; Url = $parts[1] } }
    }
    return $null
}

function Format-ReviewProgress {
    <# One line on the review of a pull request: how many of its review threads are still open. #>
    param([Parameter(Mandatory)] [int] $Open, [Parameter(Mandatory)] [int] $Total)
    if ($Total -eq 0) { return [pscustomobject]@{ Done = $false; Text = 'no review threads yet: the review-threads workflow opens one per file' } }
    if ($Open -eq 0) { return [pscustomobject]@{ Done = $true; Text = "all $Total review threads resolved: the merge is yours" } }
    return [pscustomobject]@{ Done = $false; Text = "$Open of $Total review threads open" }
}

function Invoke-ResultCheck {
    <#
    .SYNOPSIS
        Evaluates named result checks; prints them and returns @{ Failed; Html } for the result comment.
    .PARAMETER Checks
        Ordered dictionary: name -> bool, or name -> scriptblock returning bool (a throwing check fails).
    #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Checks)
    $failed = 0
    $items = foreach ($name in $Checks.Keys) {
        $value = $Checks[$name]
        $ok = $false
        try { $ok = [bool] $(if ($value -is [scriptblock]) { & $value } else { $value }) } catch { $ok = $false }
        $encoded = [System.Net.WebUtility]::HtmlEncode([string] $name)
        if ($ok) { Write-ChangeOk $name; "<li>OK: $encoded</li>" }
        else { Write-Host "    - $name" -ForegroundColor Red; $failed++; "<li><b>FAILED</b>: $encoded</li>" }
    }
    return [pscustomobject]@{ Failed = $failed; Html = ($items -join '') }
}

# --- Azure Boards ---------------------------------------------------------------

function Find-BoardItem {
    param([Parameter(Mandatory)] [string] $Type, [Parameter(Mandatory)] [string] $Title)
    $ctx = Get-ChangeContext
    $query = "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = '$($ctx.Project)' AND [System.WorkItemType] = '$Type' AND [System.Title] = '$($Title.Replace("'", "''"))'"
    $result = Invoke-BoardApi -Method Post -Path 'wit/wiql?api-version=7.1' -Body @{ query = $query }
    $first = @($result.workItems) | Select-Object -First 1
    if ($first) { return [int] $first.id }
    return $null
}

function New-BoardItem {
    <# Finds a work item by type and title, or creates it under ParentId. Returns its id. #>
    param([Parameter(Mandatory)] [hashtable] $Item, [Parameter(Mandatory)] [int] $ParentId)
    $existing = Find-BoardItem -Type $Item.Type -Title $Item.Title
    if ($existing) { Write-ChangeSkip "$($Item.Type) #$existing $($Item.Title)"; return $existing }
    $ctx = Get-ChangeContext
    $patch = [System.Collections.Generic.List[object]]::new()
    $patch.Add(@{ op = 'add'; path = '/fields/System.Title'; value = $Item.Title })
    $patch.Add(@{ op = 'add'; path = '/fields/System.AreaPath'; value = "$($ctx.Project)\$($Item.Area)" })
    # Index access, not dot access: under strict mode a missing hashtable key read with a dot throws
    if ($Item['Tags']) { $patch.Add(@{ op = 'add'; path = '/fields/System.Tags'; value = $Item['Tags'] }) }
    if ($Item['Description']) { $patch.Add(@{ op = 'add'; path = '/fields/System.Description'; value = $Item['Description'] }) }
    if ($Item['AcceptanceCriteria']) { $patch.Add(@{ op = 'add'; path = '/fields/Microsoft.VSTS.Common.AcceptanceCriteria'; value = $Item['AcceptanceCriteria'] }) }
    $patch.Add(@{ op = 'add'; path = '/relations/-'; value = @{ rel = 'System.LinkTypes.Hierarchy-Reverse'; url = "https://dev.azure.com/$($ctx.Organization)/_apis/wit/workItems/$ParentId" } })
    $type = [uri]::EscapeDataString($Item.Type)
    $created = Invoke-BoardApi -Method Post -Path "wit/workitems/`$$($type)?api-version=7.1" -ContentType 'application/json-patch+json; charset=utf-8' `
        -Body (ConvertTo-Json -InputObject $patch.ToArray() -Depth 6)
    Write-ChangeOk "$($Item.Type) #$($created.id) $($Item.Title)"
    return [int] $created.id
}

function Get-BoardItem {
    param([Parameter(Mandatory)] [int] $Id)
    return Invoke-BoardApi -Path "wit/workitems/$($Id)?api-version=7.1"
}

function Set-BoardItemField {
    param([Parameter(Mandatory)] [int] $Id, [Parameter(Mandatory)] [string] $Field, [Parameter(Mandatory)] [string] $Value)
    $body = ConvertTo-Json -InputObject @(@{ op = 'add'; path = "/fields/$Field"; value = $Value }) -Depth 3
    Invoke-BoardApi -Method Patch -Path "wit/workitems/$($Id)?api-version=7.1" -ContentType 'application/json-patch+json; charset=utf-8' -Body $body | Out-Null
}

function Set-BoardItemState {
    param([Parameter(Mandatory)] [int] $Id, [Parameter(Mandatory)] [string] $State)
    Set-BoardItemField -Id $Id -Field 'System.State' -Value $State
    Write-ChangeOk "AB#$Id -> $State"
}

function Test-BoardComment {
    <# True when a Discussion comment of the work item contains the marker, e.g. "[evidence AB#17]". #>
    param([Parameter(Mandatory)] [int] $Id, [Parameter(Mandatory)] [string] $Marker)
    $comments = (Invoke-BoardApi -Path "wit/workItems/$Id/comments?api-version=7.1-preview.4").comments
    return [bool] (@($comments) | Where-Object { $_ -and ([string] $_.text).Contains($Marker) })
}

function Add-BoardComment {
    param([Parameter(Mandatory)] [int] $Id, [Parameter(Mandatory)] [string] $Html)
    $c = Invoke-BoardApi -Method Post -Path "wit/workItems/$Id/comments?api-version=7.1-preview.4" -Body @{ text = $Html }
    Write-ChangeOk "comment $($c.id) in AB#$Id"
}

function Add-BoardAttachment {
    <# Uploads a file, attaches it to the work item and returns its URL for an <img> in a comment. #>
    param([Parameter(Mandatory)] [int] $Id, [Parameter(Mandatory)] [string] $Path)
    $name = [uri]::EscapeDataString((Split-Path -Path $Path -Leaf))
    $a = Invoke-BoardApi -Method Post -Path "wit/attachments?fileName=$name&api-version=7.1" -ContentType 'application/octet-stream' -InFile $Path
    $body = ConvertTo-Json -InputObject @(@{ op = 'add'; path = '/relations/-'; value = @{ rel = 'AttachedFile'; url = $a.url; attributes = @{ comment = 'Evidence' } } }) -Depth 6
    Invoke-BoardApi -Method Patch -Path "wit/workitems/$($Id)?api-version=7.1" -ContentType 'application/json-patch+json' -Body $body | Out-Null
    return $a.url
}

# --- Git ------------------------------------------------------------------------

function Get-BlobId {
    <# Blob id of a path at a revision ("HEAD:path"), in the index (":path"), or $null when absent. #>
    param([Parameter(Mandatory)] [string] $Spec)
    $r = Invoke-Git @('rev-parse', '--verify', '--quiet', $Spec)
    if ($r.ExitCode -ne 0) { return $null }
    return ([string] @($r.Output)[0]).Trim()
}

function Test-Baseline {
    <#
    .SYNOPSIS
        Each file must have, at Revision, the blob id the change was verified against ($null = must be absent).
    .PARAMETER Files
        Ordered dictionary: path -> @(blobBefore, blobAfter).
    #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Files, [string] $Revision = 'HEAD')
    foreach ($path in $Files.Keys) {
        $actual = Get-BlobId "${Revision}:$path"
        $expected = $Files[$path][0]
        if ($actual -ne $expected) { throw "$path at $Revision is $(if ($actual) { $actual } else { 'absent' }), expected $(if ($expected) { $expected } else { 'absent' }). Rebuild the change on the new main." }
    }
    Write-ChangeOk "$($Files.Count) files match the verified baseline"
}

function Test-StagedBlob {
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Files)
    foreach ($path in $Files.Keys) {
        $actual = Get-BlobId ":$path"
        if ($actual -ne $Files[$path][1]) { throw "Staged $path is $actual, expected $($Files[$path][1]). Stage the files again." }
    }
}

function Test-PullRequestHead {
    <#
    .SYNOPSIS
        On a resumed run: the open pull request must carry exactly this change, with the blobs it was verified with.
    .DESCRIPTION
        A run that finds its pull request already open skips the commit and goes straight to the checks and the merge.
        Without this check an earlier version of the change could be merged while the staged files had moved on
        (AB#26: PR #29 carried the files of the first run; the review follow-ups prepared later never reached it).
    #>
    param([Parameter(Mandatory)] [string] $Branch, [Parameter(Mandatory)] [System.Collections.IDictionary] $Files)
    $r = Invoke-Git @('fetch', '--quiet', 'origin', 'main', $Branch)
    if ($r.ExitCode -ne 0) { throw "git fetch origin main $Branch failed: $($r.Output -join ' ')" }
    $head = "origin/$Branch"
    $problems = [System.Collections.Generic.List[string]]::new()
    foreach ($path in $Files.Keys) {
        $actual = Get-BlobId "${head}:$path"
        $expected = $Files[$path][1]
        if ($actual -ne $expected) {
            $problems.Add("${path}: $(if ($actual) { $actual } else { 'absent' }) on the branch, $(if ($expected) { $expected } else { 'absent' }) in this change")
        }
    }
    $r = Invoke-Git @('diff', '--name-only', "origin/main...$head")
    if ($r.ExitCode -ne 0) { throw "git diff origin/main...$head failed: $($r.Output -join ' ')" }
    foreach ($path in @($r.Output)) {
        if ($path -and -not $Files.Contains([string] $path)) { $problems.Add("${path}: changed on the branch, not part of this change") }
    }
    if ($problems.Count -gt 0) {
        throw "The open pull request on $Branch does not carry this change:`n  $($problems -join "`n  ")`nDo not merge it. Close the pull request and delete the branch, then run again, or put the difference into a new work item."
    }
    Write-ChangeOk "the pull request carries the $($Files.Count) files of this change"
}

function Test-WorkingTreeChange {
    <#
    .SYNOPSIS
        Branch mode: the working copy holds exactly the files of the change, each with its verified blob.
    .DESCRIPTION
        git status may list only the paths of the change; every other change in the working copy stops the run.
        Each file of the change must hash (git hash-object, with the repository's line-ending rules) to the
        blob after the change; a file whose blob after the change is $null must be absent.
    #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Files)
    $problems = [System.Collections.Generic.List[string]]::new()
    foreach ($line in @((Invoke-Git @('status', '--porcelain', '--untracked-files=all')).Output)) {
        if (-not $line) { continue }
        $path = ([string] $line).Substring(3).Trim('"')
        if (-not $Files.Contains($path)) { $problems.Add("${path}: changed in the working copy, not part of this change") }
    }
    foreach ($path in $Files.Keys) {
        $expected = $Files[$path][1]
        $actual = $null
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $r = Invoke-Git @('hash-object', '--', $path)
            if ($r.ExitCode -ne 0) { throw "git hash-object $path failed: $($r.Output -join ' ')" }
            $actual = ([string] @($r.Output)[0]).Trim()
        }
        if ($actual -ne $expected) {
            $problems.Add("${path}: $(if ($actual) { $actual } else { 'absent' }) in the working copy, $(if ($expected) { $expected } else { 'absent' }) in this change")
        }
    }
    if ($problems.Count -gt 0) {
        throw "The working copy does not hold exactly this change:`n  $($problems -join "`n  ")`nPut the files right (or ask for them again) and run again."
    }
    Write-ChangeOk "the working copy holds the $($Files.Count) files of this change and nothing else"
}

function Test-ChangeBranch {
    <# Branch mode: the change branch is checked out and adds no commits to main yet. #>
    param([Parameter(Mandatory)] [string] $Branch)
    $current = "$(@((Invoke-Git @('branch', '--show-current')).Output) | Select-Object -First 1)".Trim()
    if (-not $current) { $current = 'a detached HEAD' }
    if ($current -ne $Branch) { throw "The working copy is on '$current', expected $Branch. Run the start script of this change first." }
    $r = Invoke-Git @('fetch', '--quiet', 'origin', 'main')
    if ($r.ExitCode -ne 0) { throw "git fetch origin main failed: $($r.Output -join ' ')" }
    $ahead = ([string] @((Invoke-Git @('rev-list', '--count', 'origin/main..HEAD')).Output)[0]).Trim()
    if ($ahead -ne '0') { throw "$Branch already has $ahead commit(s) that are not on main. The change is committed by this script only." }
    Write-ChangeOk "on $Branch, no commits beyond main"
}

function Get-ToolingTestCommand {
    <#
    .SYNOPSIS
        The command line that runs the PowerShell tooling tests of a tree, as the build job of ci.yml does.
    .DESCRIPTION
        Meant for a new pwsh process: modules left in the session by earlier change scripts (for example a module a
        Precheck imported, which becomes a nested module of SignalLog.Change) make Mock -ModuleName ambiguous.
        The last line of output is "RESULT <passed> <total> <failed> <Pester version>".
    #>
    param([Parameter(Mandatory)] [string] $Root)
    # Path.Combine, not Join-Path: no drive lookup, so a tree on another drive or platform is still named as given
    $paths = @('eng/scripts/tests', 'eng/github/tests' | ForEach-Object { "'" + ([System.IO.Path]::Combine($Root, $_) -replace "'", "''") + "'" }) -join ', '
    return 'Import-Module -Name Pester -MinimumVersion 5.5 -MaximumVersion 5.99.99; ' +
        "`$r = Invoke-Pester -Path $paths -Output Detailed -PassThru; " +
        "'RESULT {0} {1} {2} {3}' -f `$r.PassedCount, `$r.TotalCount, `$r.FailedCount, (Get-Module -Name Pester).Version"
}

function ConvertFrom-ToolingTestOutput {
    <# Reads the RESULT line of Get-ToolingTestCommand: Passed, PassedCount, TotalCount, FailedCount, Summary. #>
    param([AllowEmptyCollection()] [AllowNull()] [object[]] $Output = @())
    $line = @($Output | Where-Object { "$_" -match '^RESULT \d+ \d+ \d+ \S+$' }) | Select-Object -Last 1
    if (-not $line) { return $null }
    $parts = ([string] $line).Split(' ')
    $passed, $total, $failed = $parts[1..3] | ForEach-Object { [int] $_ }
    return [pscustomobject]@{
        Passed      = ($failed -eq 0 -and $total -gt 0)
        PassedCount = $passed
        TotalCount  = $total
        FailedCount = $failed
        Summary     = "$passed of $total passed (Pester $($parts[4]), PowerShell $($PSVersionTable.PSVersion))"
    }
}

function Invoke-ToolingTest {
    <#
    .SYNOPSIS
        Runs the PowerShell tooling tests of a tree (eng/scripts/tests, eng/github/tests) in a new pwsh process.
    .PARAMETER Root
        The tree to test: the working copy (default) or a test tree from Copy-ChangeTestTree.
    .OUTPUTS
        Passed, PassedCount, TotalCount, FailedCount, Summary. Throws when Pester reports no result.
    #>
    param([string] $Root = '.')
    Write-ChangeStep "Tooling tests (Pester, own process): $Root"
    $r = Invoke-Native -FilePath 'pwsh' -Arguments @('-NoProfile', '-NonInteractive', '-Command', (Get-ToolingTestCommand -Root $Root))
    $result = ConvertFrom-ToolingTestOutput -Output @($r.Output)
    if (-not $result) { throw "The tooling tests reported no result (exit code $($r.ExitCode)); see the output above." }
    if ($result.Passed) { Write-ChangeOk $result.Summary } else { Write-Host "    - $($result.FailedCount) tooling test(s) failed" -ForegroundColor Red }
    return $result
}

function Copy-ChangeTestTree {
    <#
    .SYNOPSIS
        Staging mode: a copy of the working copy with the change applied, for tests before the commit.
    .DESCRIPTION
        Copies the files git knows in the working copy (tracked, and untracked ones that are not ignored), then the
        staged files of the change (.github staged as github), and removes the files the change deletes.
        The copy is <staging>/build; an earlier copy is replaced. Returns its path.
    #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Files)
    $ctx = Get-ChangeContext
    $build = Join-Path -Path $ctx.Staging -ChildPath 'build'
    if (Test-Path -LiteralPath $build) { Remove-Item -LiteralPath $build -Recurse -Force }
    $listed = Invoke-Git @('-c', 'core.quotepath=off', 'ls-files', '--cached', '--others', '--exclude-standard')
    if ($listed.ExitCode -ne 0) { throw "git ls-files failed: $($listed.Output -join ' ')" }
    foreach ($path in @($listed.Output | ForEach-Object { [string] $_ } | Where-Object { $_ } | Sort-Object -Unique)) {
        if ($Files.Contains($path) -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        $target = Join-Path -Path $build -ChildPath $path
        New-Item -ItemType Directory -Path (Split-Path -Path $target -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $path -Destination $target -Force
    }
    foreach ($path in $Files.Keys) {
        if ($null -eq $Files[$path][1]) { continue }
        $target = Join-Path -Path $build -ChildPath $path
        New-Item -ItemType Directory -Path (Split-Path -Path $target -Parent) -Force | Out-Null
        Copy-Item -LiteralPath (Get-StagedSourcePath -Staging $ctx.Staging -Path $path) -Destination $target -Force
    }
    return $build
}

function Invoke-SolutionCheck {
    <#
    .SYNOPSIS
        The build job of ci.yml on the owner's machine, in the current directory.
    .DESCRIPTION
        Restore, Release build with warnings as errors, tests, format check, the banned API fitness function and the
        PowerShell tooling tests (in their own process, see Invoke-ToolingTest), stopping at the first failure.
        The build runs without persistent build servers (--disable-build-servers), so no MSBuild or compiler
        process keeps the output locked after the check.
        Returns Passed, Failed (the failed step), Tests (the summary line of dotnet test) and Tooling (the summary
        of the tooling tests).
    #>
    $steps = [ordered]@{
        restore = @('dotnet', @('restore', 'SignalLog.slnx'))
        build   = @('dotnet', @('build', 'SignalLog.slnx', '--no-restore', '--configuration', 'Release', '--disable-build-servers'))
        test    = @('dotnet', @('test', '--solution', 'SignalLog.slnx', '--no-build', '--configuration', 'Release'))
        format  = @('dotnet', @('format', 'SignalLog.slnx', '--verify-no-changes', '--no-restore'))
        banned  = @('pwsh', @('-NoProfile', '-File', (Join-Path -Path 'eng' -ChildPath 'Test-BannedApi.ps1')))
        tooling = @('pwsh', @('-NoProfile', '-NonInteractive', '-Command', (Get-ToolingTestCommand -Root '.')))
    }
    $failed = @()
    $tests = ''
    $tooling = ''
    foreach ($name in $steps.Keys) {
        Write-ChangeStep "Solution check: $name"
        $r = Invoke-Native -FilePath $steps[$name][0] -Arguments $steps[$name][1]
        # String interpolation, not [string]: a failed run may print no summary, and [string] of an empty pipeline is $null
        if ($name -eq 'test') { $tests = "$(@($r.Output) | Where-Object { "$_" -match 'total:' } | Select-Object -Last 1)".Trim() }
        if ($name -eq 'tooling') {
            # Invoke-Pester without -CI exits 0 even when tests fail: the RESULT line decides
            $result = ConvertFrom-ToolingTestOutput -Output @($r.Output)
            if ($result) { $tooling = $result.Summary }
            if (-not $result -or -not $result.Passed) { Write-Host '    - tooling failed' -ForegroundColor Red; $failed = @($name); break }
        }
        if ($r.ExitCode -ne 0) { Write-Host "    - $name failed (exit code $($r.ExitCode))" -ForegroundColor Red; $failed = @($name); break }
        Write-ChangeOk $name
    }
    return [pscustomobject]@{ Passed = ($failed.Count -eq 0); Failed = $failed; Tests = $tests; Tooling = $tooling }
}

function Test-MainInOtherWorktree {
    <#
        True when another working copy of the repository (git worktree) has main checked out. Git keeps a branch in
        one worktree only, so that copy owns main and this one waits on origin/main instead.
    #>
    $r = Invoke-Git @('worktree', 'list', '--porcelain')
    if ($r.ExitCode -ne 0) { throw "git worktree list failed: $($r.Output -join ' ')" }
    $here = "$(@((Invoke-Git @('rev-parse', '--show-toplevel')).Output) | Select-Object -First 1)".Trim()
    $path = $null
    foreach ($line in @($r.Output)) {
        $text = [string] $line
        if ($text.StartsWith('worktree ')) { $path = $text.Substring(9) }
        elseif ($text -eq 'branch refs/heads/main' -and $path -and $here -and -not (Test-SamePath -Left $path -Right $here)) { return $true }
    }
    return $false
}

function Test-SamePath {
    # git prints D:/src/SignalLog on Windows; compare full paths without trailing separators, ignoring case on Windows
    param([Parameter(Mandatory)] [string] $Left, [Parameter(Mandatory)] [string] $Right)
    $normalize = { param([string] $p) [System.IO.Path]::GetFullPath($p).TrimEnd('\', '/') }
    $comparison = if ($IsWindows -or $env:OS -eq 'Windows_NT') { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    return [string]::Equals((& $normalize $Left), (& $normalize $Right), $comparison)
}

function Update-MainBranch {
    <#
        Brings the working copy to the newest main between changes. The copy that owns main switches to it and pulls;
        a second working copy, whose main is checked out elsewhere, waits on origin/main with a detached HEAD.
    #>
    $r = Invoke-Git @('fetch', '--quiet', '--prune', 'origin', 'main')
    if ($r.ExitCode -ne 0) { throw "git fetch origin main failed (another working copy may hold a lock; run again): $($r.Output -join ' ')" }
    # Assigned in each branch: an if expression would unroll a one-element array of arrays into its strings
    if (Test-MainInOtherWorktree) { $steps = @(, @('switch', '--detach', 'origin/main')) }
    else { $steps = @(@('switch', 'main'), @('pull', '--prune')) }
    foreach ($arguments in $steps) {
        $r = Invoke-Git $arguments
        if ($r.ExitCode -ne 0) { throw "git $($arguments -join ' ') failed: $($r.Output -join ' ')" }
    }
}

function Reset-PreparedFile {
    <# Puts back files left by an interrupted run, only if they are byte-identical to the staged copies. #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Files)
    $ctx = Get-ChangeContext
    foreach ($line in @((Invoke-Git @('status', '--porcelain', '--untracked-files=all')).Output)) {
        if (-not $line) { continue }
        $status = ([string] $line).Substring(0, 2)
        $path = ([string] $line).Substring(3).Trim('"')
        $source = Get-StagedSourcePath -Staging $ctx.Staging -Path $path
        # A file the change deletes was left deleted; any other file must be byte-identical to its staged copy
        $deleted = $status -in @(' D', 'D ') -and $Files.Contains($path) -and $null -eq $Files[$path][1]
        $prepared = $deleted -or ($Files.Contains($path) -and (Test-Path -LiteralPath $source) -and (Test-Path -LiteralPath $path -PathType Leaf) -and
            ((Get-FileHash -LiteralPath $source).Hash -eq (Get-FileHash -LiteralPath $path).Hash))
        if (-not $prepared) { throw "Uncommitted change in $path that this change did not prepare. Commit or stash it, then run again." }
        if ($status -eq '??') { Remove-Item -LiteralPath $path -Force } else { Invoke-Git @('restore', '--staged', '--worktree', '--', $path) | Out-Null }
        Write-ChangeSkip "${path}: put back (left by an earlier run)"
    }
}

function Copy-StagedFile {
    <# Staging mode: copies each staged file into the working copy; a file whose blob after the change is $null is deleted. #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Files)
    $ctx = Get-ChangeContext
    foreach ($path in $Files.Keys) {
        if ($null -eq $Files[$path][1]) {
            if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
            continue
        }
        $dir = Split-Path -Path $path -Parent
        if ($dir) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Copy-Item -LiteralPath (Get-StagedSourcePath -Staging $ctx.Staging -Path $path) -Destination $path -Force
    }
}

function Add-ChangeFile {
    <#
    .SYNOPSIS
        Stages the files of a change: added and changed files with git add, deleted files with git rm --cached.
    .DESCRIPTION
        git add fails on a path that is neither in the working copy nor in the index, which is what a deletion
        already staged in an editor leaves, and then stages nothing. git rm --cached --ignore-unmatch stages a
        deletion that is only in the working copy and leaves one that is already staged as it is.
    #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Files)
    $kept = @($Files.Keys | Where-Object { $null -ne $Files[$_][1] })
    $deleted = @($Files.Keys | Where-Object { $null -eq $Files[$_][1] })
    if ($kept.Count -gt 0) {
        $r = Invoke-Git (@('add', '--') + $kept)
        if ($r.ExitCode -ne 0) { throw "git add failed: $($r.Output -join ' ')" }
    }
    if ($deleted.Count -gt 0) {
        $r = Invoke-Git (@('rm', '--cached', '--quiet', '--ignore-unmatch', '--') + $deleted)
        if ($r.ExitCode -ne 0) { throw "git rm --cached failed: $($r.Output -join ' ')" }
    }
}

function New-SignedCommit {
    <# Creates the branch, stages the files, checks their blobs, commits signed, verifies the signature and pushes. #>
    param(
        [Parameter(Mandatory)] [string] $Branch,
        [Parameter(Mandatory)] [string] $Message,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Files,
        # Branch mode: the branch exists and is checked out (Start-Change)
        [switch] $OnBranch
    )
    if (-not $OnBranch) {
        $r = Invoke-Git @('switch', '-c', $Branch)
        if ($r.ExitCode -ne 0) { throw "git switch -c $Branch failed: $($r.Output -join ' ')" }
    }
    Add-ChangeFile -Files $Files
    Test-StagedBlob -Files $Files
    $messageFile = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath 'signallog-commit-msg.txt'
    Set-Content -LiteralPath $messageFile -Value $Message -Encoding utf8NoBOM
    try {
        $r = Invoke-Git @('commit', '--file', $messageFile)
        if ($r.ExitCode -ne 0) { throw "git commit failed: $($r.Output -join ' ')" }
    }
    finally { Remove-Item -LiteralPath $messageFile -ErrorAction SilentlyContinue }
    $signature = ([string] @((Invoke-Git @('log', '-1', '--format=%G?')).Output)[0]).Trim()
    if ($signature -ne 'G') { throw "The commit is not signed with a valid key (git reports '$signature'). Stopping before push." }
    (Invoke-Git @('log', '--show-signature', '-1')).Output | Write-Host
    $r = Invoke-Git @('push', '--set-upstream', 'origin', $Branch)
    if ($r.ExitCode -ne 0) { throw "git push failed: $($r.Output -join ' ')" }
    Write-ChangeOk "signed commit pushed to $Branch"
}

# --- GitHub ---------------------------------------------------------------------

function Get-ChangePullRequest {
    param([Parameter(Mandatory)] [string] $Branch, [ValidateSet('open', 'merged')] [string] $State = 'open')
    $ctx = Get-ChangeContext
    $r = Invoke-Gh @('pr', 'list', '--repo', $ctx.Repository, '--head', $Branch, '--state', $State, '--json', 'number', '--jq', '.[0].number')
    $n = [string] @($r.Output)[0]
    if ($n -match '^\d+$') { return [int] $n }
    return $null
}

function New-ChangePullRequest {
    param([Parameter(Mandatory)] [string] $Branch, [Parameter(Mandatory)] [string] $Title, [Parameter(Mandatory)] [string] $Body)
    $ctx = Get-ChangeContext
    $r = Invoke-Gh @('pr', 'create', '--repo', $ctx.Repository, '--base', 'main', '--head', $Branch, '--title', $Title, '--body', $Body)
    if ($r.ExitCode -ne 0) { throw 'gh pr create failed' }
    for ($i = 0; $i -lt 10; $i++) {
        $n = Get-ChangePullRequest -Branch $Branch -State open
        if ($n) { Write-ChangeOk "pull request #$n"; return $n }
        Start-Sleep -Seconds 3
    }
    throw 'The new pull request was not found.'
}

function Wait-PullRequestCheck {
    <# Waits for every check of the pull request, the review-threads check included; throws on a red check. #>
    param([Parameter(Mandatory)] [int] $Number, [int] $TimeoutMinutes = 60)
    $ctx = Get-ChangeContext
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ((Get-Date) -lt $deadline) {
        $r = Invoke-Gh @('pr', 'checks', [string] $Number, '--repo', $ctx.Repository, '--json', 'name,bucket')
        $checks = if ($r.Output) { @(($r.Output -join "`n") | ConvertFrom-Json) } else { @() }
        $state = Resolve-CheckRun -Checks $checks
        if ($state.State -eq 'fail') { throw "CI failed on PR #${Number}: $($state.Failed -join ', '). Fix it in the branch and run the script again." }
        if ($state.State -eq 'pass') { Write-ChangeOk "CI: $($state.Summary)"; return $state }
        Start-Sleep -Seconds 15
    }
    throw "CI did not finish on PR #$Number within $TimeoutMinutes minutes."
}

function Get-ReviewThreadCount {
    <# State of the pull request and its review threads: @{ state; total; open }. #>
    param([Parameter(Mandatory)] [int] $Number)
    $ctx = Get-ChangeContext
    $query = 'query($owner:String!,$name:String!,$number:Int!){repository(owner:$owner,name:$name){pullRequest(number:$number){state reviewThreads(first:100){nodes{isResolved}}}}}'
    $r = Invoke-Gh @('api', 'graphql', '-F', "owner=$($ctx.Owner)", '-F', "name=$($ctx.Name)", '-F', "number=$Number", '-f', "query=$query",
        '--jq', '.data.repository.pullRequest | {state, total: (.reviewThreads.nodes | length), open: ([.reviewThreads.nodes[] | select(.isResolved | not)] | length)}')
    if ($r.ExitCode -ne 0) { throw 'GitHub GraphQL query failed' }
    return ($r.Output -join "`n") | ConvertFrom-Json
}

function Wait-ReviewAndMerge {
    <#
    .SYNOPSIS
        Opens the pull request, reports the open review threads and waits for the owner's merge.
    .DESCRIPTION
        The review gate lives on GitHub (ADR 0002 revision 3): the workflow review-threads opens a thread per changed
        file and the ruleset blocks the merge until every thread is resolved. The script only reports; it never merges.
    #>
    param([Parameter(Mandatory)] [int] $Number)
    $ctx = Get-ChangeContext
    Write-Host "    Review PR #$Number in the browser: read each file, resolve its review thread, then press 'Squash and merge'." -ForegroundColor Yellow
    Write-Host '    The script waits for your merge; Ctrl+C stops it, a later run resumes.' -ForegroundColor Yellow
    Invoke-Gh @('pr', 'view', [string] $Number, '--repo', $ctx.Repository, '--web') | Out-Null
    $last = ''
    while ($true) {
        $s = Get-ReviewThreadCount -Number $Number
        if ($s.state -eq 'MERGED') { break }
        if ($s.state -eq 'CLOSED') { throw "PR #$Number was closed without merging. Stopping." }
        $progress = Format-ReviewProgress -Open $s.open -Total $s.total
        if ($progress.Text -ne $last) {
            if ($progress.Done) { Write-ChangeOk $progress.Text } else { Write-Host "    . $($progress.Text)" -ForegroundColor DarkGray }
            $last = $progress.Text
        }
        Start-Sleep -Seconds 15
    }
    Write-ChangeOk "PR #$Number merged"
}

function Wait-Deployment {
    <# Waits for the workflow run of the merge commit to start and finish; returns @{ Id; Url }. #>
    param([Parameter(Mandatory)] [string] $Sha, [string] $Workflow = 'docs.yml', [int] $StartTimeoutSeconds = 300)
    $ctx = Get-ChangeContext
    $run = $null
    $deadline = (Get-Date).AddSeconds($StartTimeoutSeconds)
    while (-not $run -and (Get-Date) -lt $deadline) {
        $r = Invoke-Gh @('run', 'list', '--repo', $ctx.Repository, '--workflow', $Workflow, '--commit', $Sha, '--limit', '1', '--json', 'databaseId,url', '--jq', '.[] | "\(.databaseId) \(.url)"')
        $run = ConvertFrom-RunList -Lines $r.Output
        if (-not $run) { Start-Sleep -Seconds 10 }
    }
    if (-not $run) { throw "The $Workflow workflow did not start for $Sha." }
    $conclusion = Wait-WorkflowRun -Run $run -Workflow $Workflow
    if ($conclusion -ne 'success') { throw "The $Workflow workflow failed ($conclusion): $($run.Url)" }
    Write-ChangeOk "$Workflow run $($run.Id) succeeded"
    return $run
}

function Wait-WorkflowRun {
    <#
    .SYNOPSIS
        Polls a workflow run until it completes and prints each change of its state; returns its conclusion.
    .DESCRIPTION
        Replaces gh run watch, whose output the caller captured, so a run that waited showed nothing (AB#68). A
        pending run names the other runs of the workflow that hold its concurrency group, for example a deployment
        that waits for an approval, with their links; a job that waits for an approval names the run to review.
    #>
    param(
        [Parameter(Mandatory)] [pscustomobject] $Run,
        [Parameter(Mandatory)] [string] $Workflow,
        [int] $IntervalSeconds = 15
    )
    $ctx = Get-ChangeContext
    $jq = '"\(.status) \(.conclusion)", (.jobs[] | "\(.status)|\(.name)")'
    $last = $null
    while ($true) {
        $arguments = @('run', 'view', [string] $Run.Id, '--repo', $ctx.Repository)
        $r = Invoke-Gh ($arguments + @('--json', 'status,conclusion,jobs', '--jq', $jq))
        $lines = @($r.Output | Where-Object { $_ })
        if ($r.ExitCode -ne 0 -or -not $lines) { Start-Sleep -Seconds $IntervalSeconds; continue }
        $status, $conclusion = ([string] $lines[0]).Trim() -split ' ', 2
        $jobs = @($lines | Select-Object -Skip 1 | ForEach-Object {
                $jobStatus, $name = ([string] $_) -split '\|', 2
                [pscustomobject]@{ Status = $jobStatus; Name = $name }
            })
        $state = "$status; " + (($jobs | ForEach-Object { "$($_.Name): $($_.Status)" }) -join ', ')
        if ($state -ne $last) {
            Write-Host "    $Workflow run $($Run.Id): $state"
            if ($status -in @('pending', 'queued')) { Write-RunBlocker -Run $Run -Workflow $Workflow }
            if ($jobs | Where-Object { $_.Status -eq 'waiting' }) {
                Write-Host "    ! Waiting for your approval: Review deployments on $($Run.Url)" -ForegroundColor Yellow
            }
            $last = $state
        }
        if ($status -eq 'completed') { return $conclusion }
        Start-Sleep -Seconds $IntervalSeconds
    }
}

function Write-RunBlocker {
    <# Prints the other unfinished runs of the workflow: one of them holds the concurrency group of a pending run. #>
    param([Parameter(Mandatory)] [pscustomobject] $Run, [Parameter(Mandatory)] [string] $Workflow)
    $ctx = Get-ChangeContext
    $jq = '.[] | select(.status != "completed") | "\(.databaseId) \(.status) \(.headSha[0:7]) \(.url)"'
    $arguments = @('run', 'list', '--repo', $ctx.Repository, '--workflow', $Workflow, '--limit', '20')
    $r = Invoke-Gh ($arguments + @('--json', 'databaseId,status,headSha,url', '--jq', $jq))
    $others = @($r.Output | Where-Object { $_ -and ([string] $_ -split ' ')[0] -ne [string] $Run.Id })
    if (-not $others) { return }
    $message = "    ! Another $Workflow run holds the concurrency group; this run starts after it finishes:"
    Write-Host $message -ForegroundColor Yellow
    foreach ($line in $others) {
        $id, $status, $sha, $url = ([string] $line) -split ' ', 4
        $what = if ($status -eq 'waiting') { 'waits for an approval: approve or reject it' } else { $status }
        Write-Host "      run $id at $sha, $($what): $url" -ForegroundColor Yellow
    }
}

# --- The whole change ------------------------------------------------------------

function Resolve-ChangeWorkItem {
    # Step 1 of both modes: the work item by id, or found or created by title; New becomes Active
    param([Parameter(Mandatory)] [hashtable] $Change)
    # Optional keys are read by index: under strict mode a missing hashtable key read with a dot throws
    if ($Change['Story']) { $id = [int] $Change['Story'] }
    else {
        $parent = if ($Change['FeatureItem']) { New-BoardItem -Item $Change['FeatureItem'] -ParentId $Change['EpicId'] } else { [int] $Change['StoryParent'] }
        $id = New-BoardItem -Item $Change['StoryItem'] -ParentId $parent
    }
    $state = (Get-BoardItem -Id $id).fields.'System.State'
    if ($state -eq 'New') { Set-BoardItemState -Id $id -State 'Active'; $state = 'Active' }
    Write-Host "    AB#$id [$state]"
    if ($state -notin @('Active', 'Resolved')) { throw "AB#$id is '$state'; it must be Active (or Resolved on a re-run)." }
    return $id
}

function Start-Change {
    <#
    .SYNOPSIS
        Branch mode, first script: the work item is Active and its branch is checked out from an up-to-date main.
    .DESCRIPTION
        Then the files of the change are written into the working copy, where the owner can read them in the
        editor, and the publish script runs Invoke-Change with FromWorkingTree = $true. Safe to run again.
    .PARAMETER Change
        Hashtable with Story, or StoryItem (and FeatureItem with EpicId, or StoryParent), and Branch ({id} replaced).
    #>
    param([Parameter(Mandatory)] [hashtable] $Change)
    Write-ChangeStep '1. Work item'
    $id = Resolve-ChangeWorkItem -Change $Change
    $branch = Expand-ChangeText $Change.Branch @{ id = $id }

    Write-ChangeStep '2. Branch'
    # Empty on a detached HEAD (a second working copy between changes): index 0 of an empty array throws under strict mode
    $current = "$(@((Invoke-Git @('branch', '--show-current')).Output) | Select-Object -First 1)".Trim()
    if ($current -eq $branch) { Write-ChangeSkip "already on $branch" }
    else {
        if (@((Invoke-Git @('status', '--porcelain', '--untracked-files=all')).Output | Where-Object { $_ })) {
            throw "The working copy has uncommitted changes on '$current'. Commit or stash them, then run again."
        }
        Update-MainBranch
        $exists = [bool] (Invoke-Git @('branch', '--list', $branch)).Output
        # A new branch starts from origin/main, which is current in both working copies after Update-MainBranch
        $arguments = if ($exists) { @('switch', $branch) } else { @('switch', '-c', $branch, 'origin/main') }
        $r = Invoke-Git $arguments
        if ($r.ExitCode -ne 0) { throw "git $($arguments -join ' ') failed: $($r.Output -join ' ')" }
        Write-ChangeOk "$(if ($exists) { 'switched to' } else { 'created' }) $branch from origin/main"
    }
    Write-Host ''
    Write-Host "Ready: AB#$id on $branch. The files of the change go into the working copy next; then run the publish script." -ForegroundColor Green
    return [pscustomobject]@{ Id = $id; Branch = $branch }
}

function Invoke-Change {
    <#
    .SYNOPSIS
        Runs one change through the change workflow. Safe to run again: finished steps are skipped.
    .PARAMETER Change
        Hashtable with:
          FromWorkingTree  $true in branch mode: the files are already in the working copy on Branch (Start-Change);
                        otherwise they are copied from Staging\tree
          Story         int id of an existing work item, or
          StoryItem     hashtable (Type, Title, Area, Tags, AcceptanceCriteria) found or created under
          FeatureItem   hashtable found or created under EpicId (optional; else StoryParent int)
          Branch        branch name; {id} is replaced by the work item id
          Title         pull request title and commit subject; {id} replaced
          Files         ordered: path -> @(blobBefore or $null, blobAfter)
          Evidence      @{ Items = '<li>..</li>...'; Images = @('file.png', ...) } (files under Staging\evidence)
          CommitBody    commit message body; {id} replaced
          PrBody        pull request description; {id} and {evidence} replaced
          Precheck      optional scriptblock run before anything is changed
          Workflow      workflow file deployed on main (default docs.yml; $null = no deployment)
          Published     URL named in the result comment
          ResultChecks  scriptblock returning an ordered dictionary name -> bool or scriptblock
          Session       optional https URL of the Claude session that made the change: the Claude-Session trailer
                        of the commit and the last line of the pull request; without it neither is written
    #>
    param([Parameter(Mandatory)] [hashtable] $Change)
    $ctx = Get-ChangeContext
    $session = [string] $Change['Session']
    if ($session -and $session -notlike 'https://*') { throw "Session must be an https URL: $session" }

    Write-ChangeStep '1. Work item'
    $id = Resolve-ChangeWorkItem -Change $Change
    $fromTree = [bool] $Change['FromWorkingTree']

    $values = @{ id = $id; evidence = "https://dev.azure.com/$($ctx.Organization)/$($ctx.Project)/_workitems/edit/$id" }
    $branch = Expand-ChangeText $Change.Branch $values
    $title = Expand-ChangeText $Change.Title $values
    $files = $Change.Files
    $evidenceMarker = "[evidence AB#$id]"
    $resultMarker = "[result AB#$id]"
    $trailer = 'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>'
    if ($session) { $trailer += "`nClaude-Session: $session" }

    $merged = Get-ChangePullRequest -Branch $branch -State merged
    $open = Get-ChangePullRequest -Branch $branch -State open
    $resumed = [bool] $open

    if (-not $merged -and -not $open) {
        if ($fromTree) {
            Write-ChangeStep '2. Branch, baseline and working copy'
            Test-ChangeBranch -Branch $branch
            Test-Baseline -Files $files -Revision 'origin/main'
            Test-WorkingTreeChange -Files $files
            if ($Change['Precheck']) { & $Change['Precheck'] }
            Write-ChangeStep '3. Evidence'
        }
        else {
            Write-ChangeStep '2. Base and baseline'
            Reset-PreparedFile -Files $files
            Update-MainBranch
            Test-Baseline -Files $files -Revision 'HEAD'
            if ($Change['Precheck']) { & $Change['Precheck'] }

            Write-ChangeStep '3. Files and evidence'
            Copy-StagedFile -Files $files
        }
        if (-not (Test-BoardComment -Id $id -Marker $evidenceMarker)) {
            $images = foreach ($image in @($Change['Evidence']['Images'])) {
                if (-not $image) { continue }
                $url = Add-BoardAttachment -Id $id -Path (Join-Path -Path (Join-Path -Path $ctx.Staging -ChildPath 'evidence') -ChildPath $image)
                "<p><img src=`"$url`" alt=`"$([System.Net.WebUtility]::HtmlEncode($image))`"/></p>"
            }
            $rows = ($files.Keys | ForEach-Object { if ($files[$_][1]) { "<li><code>$_</code>: blob <code>$($files[$_][1].Substring(0, 12))</code></li>" } else { "<li><code>$_</code>: deleted</li>" } }) -join ''
            $items = Expand-ChangeText ([string] $Change['Evidence']['Items']) $values
            Add-BoardComment -Id $id -Html "<p><b>$evidenceMarker</b> Checked before the pull request (change workflow, step 3).</p><ol>$items</ol><p>Files (git blob after the change):</p><ul>$rows</ul>$($images -join '')"
        }
        else { Write-ChangeSkip 'evidence comment already in the work item' }

        Write-ChangeStep '4. Signed commit and pull request'
        $message = "$title`n`n$((Expand-ChangeText $Change.CommitBody $values).Trim())`n`nWork item: AB#$id`n`n$trailer"
        New-SignedCommit -Branch $branch -Message $message -Files $files -OnBranch:$fromTree
        $generated = '🤖 Generated with [Claude Code](https://claude.com/claude-code)'
        $body = "$((Expand-ChangeText $Change.PrBody $values).Trim())`n`n$generated"
        if ($session) { $body += "`n`n$session" }
        $open = New-ChangePullRequest -Branch $branch -Title $title -Body $body
        if ((Get-BoardItem -Id $id).fields.'System.State' -ne 'Resolved') { Set-BoardItemState -Id $id -State 'Resolved' }
    }

    if (-not $merged) {
        if ($resumed) {
            Write-ChangeStep "4. Pull request #$open already open: does it carry this change?"
            Test-PullRequestHead -Branch $branch -Files $files
        }
        Write-ChangeStep "5. CI on PR #$open"
        Wait-PullRequestCheck -Number $open | Out-Null
        Write-ChangeStep '6. Review and merge (yours)'
        Wait-ReviewAndMerge -Number $open
        $merged = $open
    }

    Write-ChangeStep '7. Deployment and result'
    Update-MainBranch
    if ((Invoke-Git @('branch', '--list', $branch)).Output) { Invoke-Git @('branch', '-D', $branch) | Out-Null }
    $sha = ([string] @((Invoke-Gh @('pr', 'view', [string] $merged, '--repo', $ctx.Repository, '--json', 'mergeCommit', '--jq', '.mergeCommit.oid')).Output)[0]).Trim()
    $workflow = if ($Change.ContainsKey('Workflow')) { $Change.Workflow } else { 'docs.yml' }
    $deployLine = 'Deployment: none for this change'
    if ($workflow) {
        $run = Wait-Deployment -Sha $sha -Workflow $workflow
        $deployLine = "Deployment: <a href=`"$($run.Url)`">$workflow run $($run.Id)</a>, success"
        Start-Sleep -Seconds 30
    }
    $result = Invoke-ResultCheck -Checks (& $Change.ResultChecks)

    if (-not (Test-BoardComment -Id $id -Marker $resultMarker)) {
        $published = if ($Change['Published']) { "<li>Published: <a href=`"$($Change['Published'])`">$($Change['Published'])</a></li>" } else { '' }
        Add-BoardComment -Id $id -Html @"
<p><b>$resultMarker</b> After merge (change workflow, step 8).</p>
<ul>
<li>Pull request: <a href="https://github.com/$($ctx.Repository)/pull/$merged">#$merged</a></li>
<li>Merge commit: <a href="https://github.com/$($ctx.Repository)/commit/$sha"><code>$($sha.Substring(0, 7))</code></a></li>
<li>$deployLine</li>
$published
</ul>
<p>Result checks:</p><ul>$($result.Html)</ul>
<p>Closing this work item is the owner's decision.</p>
"@
    }

    Write-Host ''
    if ($result.Failed) {
        Write-Warning "$($result.Failed) result check(s) failed; see the result comment in AB#$id. Leave the work item open; staging kept at $($ctx.Staging)."
    }
    else {
        Remove-Item -LiteralPath $ctx.Staging -Recurse -Force
        Write-Host "Done. Read the evidence and result in AB#$id and close it by hand: $($values.evidence)" -ForegroundColor Green
    }
    return [pscustomobject]@{ Id = $id; PullRequest = $merged; MergeCommit = $sha; Failed = $result.Failed }
}

Export-ModuleMember -Function @(
    'Initialize-ChangeContext', 'Get-ChangeContext', 'Start-Change', 'Invoke-Change', 'Invoke-SolutionCheck',
    'Get-ToolingTestCommand', 'ConvertFrom-ToolingTestOutput', 'Invoke-ToolingTest', 'Copy-ChangeTestTree',
    'Expand-ChangeText', 'Get-StagedSourcePath', 'Resolve-CheckRun', 'ConvertFrom-RunList', 'Format-ReviewProgress', 'Invoke-ResultCheck',
    'Find-BoardItem', 'New-BoardItem', 'Get-BoardItem', 'Set-BoardItemField', 'Set-BoardItemState', 'Test-BoardComment', 'Add-BoardComment', 'Add-BoardAttachment',
    'Get-BlobId', 'Test-Baseline', 'Test-StagedBlob', 'Test-PullRequestHead', 'Test-WorkingTreeChange', 'Test-ChangeBranch', 'Update-MainBranch', 'Test-MainInOtherWorktree', 'Reset-PreparedFile', 'Copy-StagedFile', 'Add-ChangeFile', 'New-SignedCommit',
    'Get-ChangePullRequest', 'New-ChangePullRequest', 'Wait-PullRequestCheck', 'Get-ReviewThreadCount', 'Wait-ReviewAndMerge', 'Wait-Deployment',
    'Wait-WorkflowRun'
)
