<#
.SYNOPSIS
    Starts the local platform (ADR 0016, environment "local") and checks that each part answers.
.DESCRIPTION
    - Docker engine: started with "docker desktop start" when it does not answer (Docker Desktop 4.37 or later).
    - Service Bus emulator and its SQL Server in Docker (docker-compose.yml, servicebus-config.json): topic price-ticks
      with the subscriptions persist and live-push (ADR 0009). The emulator keeps no messages over a restart.
    - Cosmos DB emulator, native on Windows: started when it does not answer on https://localhost:8081. The database
      and containers of ADR 0008 are then created from cosmos-config.json when they do not exist.
    - Azurite from Visual Studio: started when nothing listens on port 10000.
    Running the script accepts the licence terms of the Service Bus emulator and SQL Server for Linux (decision of the
    owner, 2026-11-28): on the first run it prints the links to the terms and writes .env next to docker-compose.yml
    with ACCEPT_EULA=Y and a generated SQL password; .env is ignored by git. It never waits for input. When a part does not come up, it
    prints the state and the last log lines of the containers. -Stop stops and removes the containers.

    F5 on the AppHost (eng/local/SignalLog.AppHost, ADR 0028) needs none of this by hand: Aspire runs its own Service
    Bus emulator and Azurite, and calls this script with -DockerOnly and -CosmosOnly. Run the script yourself for
    func start without Aspire and for the integration tests.
.PARAMETER Stop
    Stops and removes the containers; the Cosmos DB emulator and Azurite keep running.
.PARAMETER DockerOnly
    Only the Docker engine: starts Docker Desktop when the engine does not answer, and waits for it. No containers.
.PARAMETER CosmosOnly
    Only the Cosmos DB emulator, its database and containers, and the reference data: no Docker and no Azurite.
.EXAMPLE
    pwsh -File eng/local/Start-LocalPlatform.ps1
.EXAMPLE
    pwsh -File eng/local/Start-LocalPlatform.ps1 -Stop
.EXAMPLE
    pwsh -File eng/local/Start-LocalPlatform.ps1 -DockerOnly
.EXAMPLE
    pwsh -File eng/local/Start-LocalPlatform.ps1 -CosmosOnly
#>
[CmdletBinding(DefaultParameterSetName = 'Start')]
param(
    [Parameter(ParameterSetName = 'Stop')] [switch] $Stop,
    [Parameter(ParameterSetName = 'DockerOnly')] [switch] $DockerOnly,
    [Parameter(ParameterSetName = 'CosmosOnly')] [switch] $CosmosOnly
)

$ErrorActionPreference = 'Stop'

$here = $PSScriptRoot
$compose = Join-Path -Path $here -ChildPath 'docker-compose.yml'
$envFile = Join-Path -Path $here -ChildPath '.env'
$composeArguments = @('compose', '--file', $compose, '--env-file', $envFile)

function Write-Step([string] $Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Ok([string] $Text) { Write-Host "    + $Text" -ForegroundColor Green }
function Write-Skip([string] $Text) { Write-Host "    = $Text" -ForegroundColor DarkGray }

function Wait-Until([scriptblock] $Condition, [int] $Seconds) {
    # Polls every 3 seconds; returns whether the condition became true in time
    $deadline = [DateTime]::UtcNow.AddSeconds($Seconds)
    while ([DateTime]::UtcNow -lt $deadline) {
        if (& $Condition) { return $true }
        Start-Sleep -Seconds 3
    }
    return [bool] (& $Condition)
}

function Test-Http([string] $Uri) {
    try { return (Invoke-WebRequest -Uri $Uri -UseBasicParsing -TimeoutSec 5 -SkipCertificateCheck).StatusCode -eq 200 }
    catch { return $false }
}

function Test-DockerEngine {
    & docker info --format '{{.ServerVersion}}' *> $null
    return $LASTEXITCODE -eq 0
}

function New-SqlPassword {
    # 24 characters with upper and lower case letters, digits and symbols: meets the SQL Server password policy
    $sets = @('ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnopqrstuvwxyz', '23456789', '!@#%^*_-+=')
    $all = -join $sets
    $chars = [System.Collections.Generic.List[char]]::new()
    foreach ($set in $sets) { $chars.Add($set[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($set.Length)]) }
    while ($chars.Count -lt 24) { $chars.Add($all[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($all.Length)]) }
    return -join ($chars | Sort-Object { [System.Security.Cryptography.RandomNumberGenerator]::GetInt32([int]::MaxValue) })
}

if (-not $CosmosOnly) {
    Write-Step 'Docker'
    if (-not (Get-Command -Name docker -ErrorAction SilentlyContinue)) {
        throw 'docker is not on the PATH. Install Docker Desktop, open a new terminal and run the script again.'
    }
    if (Test-DockerEngine) { Write-Skip 'the engine is already running' }
    elseif ($Stop) {
        Write-Skip 'the engine is not running, so no container runs either'
        return
    }
    else {
        Write-Host '    Starting Docker Desktop; this can take a few minutes'
        & docker desktop start --timeout 180
        # The engine decides, not the exit code: the command also fails when Docker Desktop is already starting
        if (-not (Wait-Until { Test-DockerEngine } 60)) {
            throw 'The Docker engine did not start. Open Docker Desktop: it shows the reason, such as terms to accept.'
        }
        Write-Ok 'Docker Desktop started; the engine is running'
    }
    if ($DockerOnly) { return }

    if ($Stop) {
        Write-Step 'Stop'
        if (Test-Path -LiteralPath $envFile) { & docker @composeArguments down }
        else { & docker compose --file $compose down }
        if ($LASTEXITCODE -ne 0) { throw 'docker compose down failed.' }
        Write-Ok 'containers stopped and removed; the Cosmos DB emulator and Azurite keep running'
        return
    }

    Write-Step '.env (licence terms and SQL password)'
    if (Test-Path -LiteralPath $envFile) { Write-Skip '.env exists' }
    else {
        Write-Host '    Running this script accepts the licence terms of the Service Bus emulator and SQL Server for Linux:'
        Write-Host '    - https://github.com/Azure/azure-service-bus-emulator-installer/blob/main/EMULATOR_EULA.txt'
        Write-Host '    - https://go.microsoft.com/fwlink/?linkid=857698 (SQL Server Developer edition)'
        Set-Content -LiteralPath $envFile -Encoding utf8NoBOM -Value @(
            '# Written by Start-LocalPlatform.ps1; ignored by git. Delete it to get a new SQL password.'
            'ACCEPT_EULA=Y'
            "SQL_PASSWORD=$(New-SqlPassword)"
        )
        Write-Ok ".env written to $envFile"
    }

    Write-Step 'Service Bus emulator (Docker)'
    & docker @composeArguments up --detach
    if ($LASTEXITCODE -ne 0) { throw 'docker compose up failed.' }
    if (Wait-Until { Test-Http 'http://localhost:5300/health' } 180) { Write-Ok 'healthy on http://localhost:5300/health; AMQP on localhost:5672' }
    else {
        & docker @composeArguments ps
        & docker @composeArguments logs --tail 50
        throw 'The Service Bus emulator did not become healthy in 180 seconds; the state and logs are above.'
    }
}

Write-Step 'Cosmos DB emulator (Windows)'
$cosmosProbe = 'https://localhost:8081/_explorer/index.html'
if (Test-Http $cosmosProbe) { Write-Skip 'already running on https://localhost:8081' }
else {
    $cosmosExe = Join-Path -Path $env:ProgramFiles -ChildPath 'Azure Cosmos DB Emulator\Microsoft.Azure.Cosmos.Emulator.exe'
    if (-not (Test-Path -LiteralPath $cosmosExe)) { throw "The Cosmos DB emulator is not installed ($cosmosExe). Install it from https://aka.ms/cosmosdb-emulator." }
    Start-Process -FilePath $cosmosExe -ArgumentList '/NoUI', '/NoExplorer'
    if (Wait-Until { Test-Http $cosmosProbe } 180) { Write-Ok 'started; https://localhost:8081' }
    else { throw 'The Cosmos DB emulator did not answer in 180 seconds. Start it from the Start menu and run the script again.' }
}

Write-Step 'Cosmos DB database and containers (cosmos-config.json)'
# [ms-cosmos-emulator]: https://learn.microsoft.com/azure/cosmos-db/emulator
# The well-known key of the emulator, the same on every machine [ms-cosmos-emulator]; the apps never create resources
$cosmosKey = 'C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw=='
Import-Module -Name (Join-Path -Path $here -ChildPath 'SignalLog.Cosmos.psm1') -Force
$cosmosConfig = Join-Path -Path $here -ChildPath 'cosmos-config.json'
Initialize-CosmosResource -Endpoint 'https://localhost:8081/' -Key $cosmosKey -ConfigPath $cosmosConfig |
    ForEach-Object { if ($_ -like '*: created') { Write-Ok $_ } else { Write-Skip $_ } }

Write-Step 'Cosmos DB reference data (contracts/reference, ADR 0025)'
$repositoryRoot = Split-Path -Parent (Split-Path -Parent $here)
$referenceFolder = Join-Path -Path (Join-Path -Path $repositoryRoot -ChildPath 'contracts') -ChildPath 'reference'
Sync-CosmosReferenceData -Endpoint 'https://localhost:8081/' -Key $cosmosKey -Database 'signallog' `
    -Folder $referenceFolder | ForEach-Object { Write-Ok $_ }

if ($CosmosOnly) {
    Write-Host ''
    Write-Host 'The Cosmos DB emulator is ready.' -ForegroundColor Green
    return
}

Write-Step 'Azurite (Visual Studio)'
if (Get-NetTCPConnection -LocalPort 10000 -State Listen -ErrorAction SilentlyContinue) { Write-Skip 'already listening on port 10000' }
else {
    $azurite = Get-ChildItem -Path (Join-Path -Path $env:ProgramFiles -ChildPath 'Microsoft Visual Studio') -Filter 'azurite.exe' -File -Recurse -Depth 9 -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $azurite) { throw 'Azurite was not found. Install the Azure development workload of Visual Studio.' }
    $data = Join-Path -Path $env:LOCALAPPDATA -ChildPath 'SignalLog\azurite'
    $null = New-Item -ItemType Directory -Path $data -Force
    Start-Process -FilePath $azurite.FullName -ArgumentList '--silent', '--location', "`"$data`"" -WindowStyle Hidden
    if (Wait-Until { [bool] (Get-NetTCPConnection -LocalPort 10000 -State Listen -ErrorAction SilentlyContinue) } 30) { Write-Ok "started; data in $data" }
    else { throw 'Azurite did not start listening on port 10000 in 30 seconds.' }
}

Write-Host ''
Write-Host 'The local platform is up. Connection settings for local.settings.json are in eng/local/README.md.' -ForegroundColor Green
