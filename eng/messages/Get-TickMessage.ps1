#Requires -Version 7.2
<#
.SYNOPSIS
    Shows the ticks that lie in the dead-letter queue of the subscription persist, or that wait in it, one object per
    tick (ADR 0009).
.DESCRIPTION
    Only looks: the script peeks at the messages, so it locks, removes and changes nothing, and can run while the
    ingestion works. It decompresses and splits envelopes with the code of the ingestion. Error says what is wrong with
    the tick itself; Reason and ErrorDescription are those of the whole message.

    For Prod it signs in as the user of the Azure CLI, who needs the role Azure Service Bus Data Receiver
    (dataReaderPrincipalIds in infra/environment/prod.bicepparam, ADR 0005). Needs the .NET SDK of global.json.
.PARAMETER Environment
    Prod, or Local for the emulator of eng/local. Another emulator: its connection string in the environment variable
    SIGNALLOG_SERVICEBUS_CONNECTION.
.PARAMETER Queue
    DeadLetter for the messages that were given up (default), Active for those that wait.
.PARAMETER First
    The most messages to read, the oldest first.
.PARAMETER SnapshotPath
    Also keeps the messages, byte for byte, in this file. The dead-letter queue is then free to be emptied.
.PARAMETER Path
    Reads such a file instead of Service Bus, without any sign-in.
.EXAMPLE
    ./eng/messages/Get-TickMessage.ps1 -SnapshotPath ./dead-letter.json | Out-GridView

    A window with search and filters over every tick, and a copy of the messages. On Linux and in Cloud Shell use
    Out-ConsoleGridView of the module Microsoft.PowerShell.ConsoleGuiTools.
.EXAMPLE
    ./eng/messages/Get-TickMessage.ps1 -Path ./dead-letter.json | Where-Object Error | Group-Object InstrumentId

    How many bad ticks each instrument has, from the copy.
.EXAMPLE
    ./eng/messages/Get-TickMessage.ps1 | Where-Object TickId -EQ '01a1b54a-366b-7c2e-9a41-5f0e8c2a7b19' | Format-List
#>
[CmdletBinding(DefaultParameterSetName = 'ServiceBus')]
[OutputType([pscustomobject])]
param(
    [Parameter(ParameterSetName = 'ServiceBus')] [ValidateSet('Prod', 'Local')] [string] $Environment = 'Prod',
    [Parameter(ParameterSetName = 'ServiceBus')] [ValidateSet('DeadLetter', 'Active')] [string] $Queue = 'DeadLetter',
    [Parameter(ParameterSetName = 'ServiceBus')] [ValidateRange(1, 100000)] [int] $First = 1000,
    [Parameter(ParameterSetName = 'ServiceBus')] [string] $SnapshotPath,
    [Parameter(ParameterSetName = 'File', Mandatory)] [string] $Path
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$connectionVariable = 'SIGNALLOG_SERVICEBUS_CONNECTION'
# The fixed connection string of the emulator [ms-service-bus-emulator]; SAS_KEY_VALUE is no secret, it stands there
# as is. https://learn.microsoft.com/azure/service-bus-messaging/test-locally-with-service-bus-emulator
$emulatorConnection = 'Endpoint=sb://localhost;SharedAccessKeyName=RootManageSharedAccessKey;' +
    'SharedAccessKey=SAS_KEY_VALUE;UseDevelopmentEmulator=true;'

$arguments = @()
$previousConnection = [System.Environment]::GetEnvironmentVariable($connectionVariable)
if ($PSCmdlet.ParameterSetName -eq 'File') {
    $arguments += '--path', (Resolve-Path -LiteralPath $Path).ProviderPath
}
else {
    $arguments += '--queue', $Queue, '--first', "$First"
    if ($SnapshotPath) {
        # .NET has a current folder of its own, so the path is made absolute here
        $arguments += '--snapshot', $PSCmdlet.GetUnresolvedProviderPathFromPSPath($SnapshotPath)
    }
    if ($Environment -eq 'Prod') {
        Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../azure/SignalLog.Azure.psm1') -Force
        $namespace = "$(Invoke-AzCli @('stack', 'group', 'show', '--name', 'stack-signallog-prod',
                '--resource-group', 'rg-signallog-prod', '--query', 'outputs.serviceBusHostName.value',
                '--output', 'tsv'))".Trim()
        $arguments += '--namespace', $namespace
    }
    elseif (-not $previousConnection) {
        [System.Environment]::SetEnvironmentVariable($connectionVariable, $emulatorConnection)
    }
}

$project = Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.MessageReader'
try {
    $lines = @(dotnet run --project $project --configuration Release -- @arguments)
    if ($LASTEXITCODE -ne 0) {
        throw "Reading the messages failed with exit code $LASTEXITCODE.$([System.Environment]::NewLine)$($lines -join
            [System.Environment]::NewLine)"
    }
}
finally {
    [System.Environment]::SetEnvironmentVariable($connectionVariable, $previousConnection)
}

foreach ($line in $lines) { $line | ConvertFrom-Json }
