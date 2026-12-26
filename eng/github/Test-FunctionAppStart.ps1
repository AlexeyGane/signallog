#Requires -Version 7.2
<#
.SYNOPSIS
    Publishes the function apps and proves that the worker of each one starts from the published files
    (ADR 0023 revision 3).

.DESCRIPTION
    Run by the job build of ci.yml, and by hand before a push. Publishes each app as functions.yml does and starts its
    worker with the app settings of infra/environment/main.bicep. Needs the .NET SDK and no emulator, no secret and no
    sign-in to Azure. Checks every app, then fails with the name of each one that does not start and the reason.

.PARAMETER Root
    The working copy to check. Default: the one that holds this script. Another one checks an earlier commit.

.EXAMPLE
    ./eng/github/Test-FunctionAppStart.ps1
#>
[CmdletBinding()]
param([string] $Root = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.FunctionApps.psm1') -Force

$settings = (Import-PowerShellDataFile -LiteralPath (
        Join-Path -Path $PSScriptRoot -ChildPath 'function-apps.settings.psd1')).Worker
$infra = Join-Path -Path $Root -ChildPath 'infra/environment'
$definitions = @{
    Environment = Get-Content -Raw -LiteralPath (Join-Path -Path $infra -ChildPath 'main.bicep')
    Module      = Get-Content -Raw -LiteralPath (Join-Path -Path $infra -ChildPath 'modules/function-app.bicep')
    StandIn     = $settings.StandIns
}
$output = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "signallog-start-$([guid]::NewGuid())"
try {
    $results = foreach ($app in Get-FunctionAppDefinition @definitions) {
        $folder = Join-Path -Path $output -ChildPath $app.Name
        # The command of functions.yml
        dotnet publish (Join-Path -Path $Root -ChildPath $app.Project) --configuration Release --output $folder |
            Out-Host
        if ($LASTEXITCODE -ne 0) { throw "Publishing $($app.Project) failed with exit code $LASTEXITCODE" }

        $limits = @{ TimeoutSeconds = $settings.TimeoutSeconds; PollMilliseconds = $settings.PollMilliseconds }
        $start = Test-WorkerStart -Folder $folder -Settings $app.Settings @limits
        if (-not $start.Started) {
            Write-Host "::group::Output of $($app.Name)"
            $start.Output | Out-Host
            Write-Host '::endgroup::'
        }
        [pscustomobject]@{ Name = $app.Name; Started = $start.Started; Detail = $start.Detail }
    }
}
finally {
    if (Test-Path -LiteralPath $output) { Remove-Item -LiteralPath $output -Recurse -Force }
}
# Not exit 1: the step that calls the script would go on, and only $LASTEXITCODE would tell
if (-not (Write-StartResult -Title 'Function apps start from their published files' -Result $results)) {
    throw 'Not every function app starts; the errors above say why'
}
