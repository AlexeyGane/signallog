#Requires -Version 7.2
<#
.SYNOPSIS
    Which parts of SignalLog a run of deploy.yml deploys to prod, and the record of what reached prod
    (ADR 0023 revision 2).

.DESCRIPTION
    A part is what one reusable workflow deploys: iac, functions or web. After each attempt to deploy a part,
    deploy.yml records the commit and the result as a GitHub deployment on the GitHub Environment of the part, with a
    task of its own. GitHub also creates a deployment for each job of an environment, but that one names the commit
    of main that the run started from, which is not the deployed commit when the run rolls back.

    On a push, Get-DeploymentDecision compares the commit with the newest record of the part:
      - no record                          -> deploy
      - the last attempt did not succeed   -> deploy: it may have stopped midway
      - the record is newer than the push  -> leave out: two runs changed places in the queue
      - a file of the part differs         -> deploy
      - no file of the part differs        -> leave out
    A manual run deploys the parts that it names.

    New-DeploymentPlan.ps1 reads Git and GitHub and writes the plan; Save-DeploymentRecord.ps1 writes the records.
#>

Set-StrictMode -Version Latest

# The task of the records; the deployments that GitHub creates for a job have the task deploy
$script:RecordTask = 'signallog-record'

# In the order of the deployment. Paths have the syntax of on.push.paths; the union of all of them is the filter of
# deploy.yml. Environment is the GitHub Environment of the job that deploys the part
$script:Parts = @(
    [pscustomobject]@{
        Name        = 'iac'
        Environment = 'prod'
        # The template, the schema that API Management validates a tick against, the OpenAPI document of the Query API
        # and the reference data that the deploy job loads into Cosmos DB (ADR 0025)
        Paths       = @(
            'infra/bicepconfig.json'
            'infra/environment/**'
            '.github/workflows/iac.yml'
            'contracts/schemas/**'
            'contracts/openapi/**'
            'contracts/reference/**'
        )
    }
    [pscustomobject]@{
        Name        = 'functions'
        Environment = 'prod-code'
        # The projects of the function apps and what builds them
        Paths       = @(
            'src/**'
            '!src/SignalLog.Web/**'
            'contracts/schemas/**'
            'Directory.Build.props'
            'Directory.Packages.props'
            'global.json'
        )
    }
    [pscustomobject]@{
        Name        = 'web'
        Environment = 'prod-web'
        Paths       = @(
            'src/SignalLog.Web/**'
            'contracts/schemas/**'
            'contracts/openapi/**'
        )
    }
)

function Get-DeploymentPart {
    <# The parts in the order of the deployment: Name, Environment and Paths. #>
    return $script:Parts
}

function Get-DeploymentRecordTask {
    <# The task that tells a record apart from the deployments that GitHub creates for the jobs. #>
    return $script:RecordTask
}

function ConvertTo-GitPathspec {
    <# A pattern of on.push.paths as a pathspec of Git; with glob, ** crosses folders and * does not. #>
    param([Parameter(Mandatory)] [string] $Path)
    if ($Path.StartsWith('!')) { return ":(exclude,glob)$($Path.Substring(1))" }
    return ":(glob)$Path"
}

function Get-LatestDeploymentRecord {
    <#
    .SYNOPSIS
        The newest record among the deployments of an environment, or $null.
    .PARAMETER Deployments
        Deployments as GitHub returns them: id, sha, task, payload.
    .OUTPUTS
        Sha and Succeeded.
    #>
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Deployments)
    $latest = $Deployments | Where-Object { $_ -and $_.task -eq $script:RecordTask } |
        Sort-Object -Property { [long] $_.id } -Descending | Select-Object -First 1
    if (-not $latest) { return $null }
    # The result is in the payload and not read from the statuses: GitHub sets the status of an older deployment to
    # inactive as soon as a newer one of the same environment succeeds
    $payload = if ($latest.payload -is [string]) { $latest.payload | ConvertFrom-Json } else { $latest.payload }
    return [pscustomobject]@{ Sha = [string] $latest.sha; Succeeded = $payload.result -eq 'success' }
}

function Get-DeploymentDecision {
    <#
    .SYNOPSIS
        Decides whether a run deploys one part, and says why.
    .PARAMETER Name
        The part: iac, functions or web.
    .PARAMETER Requested
        What a manual run asks for: all or the name of a part. Empty on a push.
    .PARAMETER Record
        The newest record of the part (Get-LatestDeploymentRecord), or $null.
    .PARAMETER IsOlder
        The commit is an ancestor of the commit of the record, and not the same commit.
    .PARAMETER ChangedFiles
        The files of the part that differ between the commit of the record and the commit of the run; $null when Git
        cannot compare them.
    .OUTPUTS
        Name, Deploy and Reason.
    #>
    param(
        [Parameter(Mandatory)] [string] $Name,
        [AllowEmptyString()] [string] $Requested = '',
        [AllowNull()] [object] $Record,
        [bool] $IsOlder = $false,
        [AllowNull()] [AllowEmptyCollection()] [object] $ChangedFiles
    )
    $deploy = $true
    if ($Requested) {
        $deploy = $Requested -in @('all', $Name)
        $reason = if ($deploy) { 'the manual run asks for it' } else { "the manual run asks for $Requested only" }
    }
    elseif (-not $Record) {
        $reason = 'no deployment is recorded yet'
    }
    else {
        $short = $Record.Sha.Substring(0, 7)
        if ($IsOlder) {
            $deploy = $false
            $reason = "a newer commit, $short, was deployed already"
        }
        elseif (-not $Record.Succeeded) {
            $reason = "the last attempt, at $short, did not succeed"
        }
        elseif ($null -eq $ChangedFiles) {
            $reason = "the commit that was deployed last, $short, cannot be compared"
        }
        else {
            $files = @($ChangedFiles)
            $deploy = $files.Count -gt 0
            $reason = if ($deploy) {
                $more = if ($files.Count -gt 1) { " and $($files.Count - 1) more" } else { '' }
                "changed since ${short}: ``$($files[0])``$more"
            }
            else { "no change since $short" }
        }
    }

    return [pscustomobject]@{ Name = $Name; Deploy = $deploy; Reason = $reason }
}

function Get-DeploymentRecordBody {
    <#
    .SYNOPSIS
        The body of the request that records an attempt to deploy a part, or $null when the part was not attempted.
    .PARAMETER Result
        The result of the job in deploy.yml: success, failure, cancelled or skipped.
    #>
    param(
        [Parameter(Mandatory)] [object] $Part,
        [Parameter(Mandatory)] [ValidatePattern('^[0-9a-f]{40}$')] [string] $Sha,
        [Parameter(Mandatory)] [ValidateSet('success', 'failure', 'cancelled', 'skipped')] [string] $Result,
        [Parameter(Mandatory)] [string] $RunId
    )
    if ($Result -eq 'skipped') { return $null }

    return [ordered]@{
        ref               = $Sha
        environment       = $Part.Environment
        task              = $script:RecordTask
        description       = "$($Part.Name): $Result"
        payload           = @{ result = $Result; run = $RunId }
        # Off, or GitHub merges main into an older commit and deploys the merge
        auto_merge        = $false
        # None, or GitHub refuses while a check of the commit, such as this run, is not finished
        required_contexts = @()
    }
}

Export-ModuleMember -Function @(
    'Get-DeploymentPart', 'Get-DeploymentRecordTask', 'ConvertTo-GitPathspec', 'Get-LatestDeploymentRecord',
    'Get-DeploymentDecision', 'Get-DeploymentRecordBody'
)
