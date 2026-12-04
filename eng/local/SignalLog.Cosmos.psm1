#Requires -Version 7.2
<#
.SYNOPSIS
    Creates the Cosmos DB database and containers of ADR 0008 in the local emulator, from cosmos-config.json.

.DESCRIPTION
    The apps never create Cosmos DB resources; in Azure they come from the infrastructure code, and locally
    Start-LocalPlatform.ps1 calls Initialize-CosmosResource. The module talks to the REST API with the master key
    of the emulator, so it needs no SDK. A database or container that already exists is left as it is, also when its
    settings differ from the config: delete it in the Data Explorer to create it again.
#>

Set-StrictMode -Version Latest

$script:ApiVersion = '2018-12-31'

function Get-CosmosAuthorization {
    <#
    .SYNOPSIS
        The Authorization header value of a request signed with a master key [cosmos-rest-auth].
    .PARAMETER ResourceLink
        The link of the resource, case as it is: "" for the list of databases, "dbs/signallog" for its containers.
    .PARAMETER Date
        The x-ms-date header of the same request, in RFC 1123 format.
    #>
    param(
        [Parameter(Mandatory)] [string] $Verb,
        [Parameter(Mandatory)] [string] $ResourceType,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $ResourceLink,
        [Parameter(Mandatory)] [string] $Date,
        [Parameter(Mandatory)] [string] $Key
    )

    $payload = "{0}`n{1}`n{2}`n{3}`n`n" -f $Verb.ToLowerInvariant(), $ResourceType.ToLowerInvariant(), $ResourceLink,
        $Date.ToLowerInvariant()
    $hmac = [System.Security.Cryptography.HMACSHA256]::new([Convert]::FromBase64String($Key))
    try {
        $signature = [Convert]::ToBase64String($hmac.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($payload)))
    }
    finally {
        $hmac.Dispose()
    }

    return [Uri]::EscapeDataString("type=master&ver=1.0&sig=$signature")
}

function Invoke-CosmosRequest {
    <# Sends one signed request; returns the status code, so the caller decides what HTTP 409 Conflict means. #>
    param(
        [Parameter(Mandatory)] [Uri] $Endpoint,
        [Parameter(Mandatory)] [string] $Key,
        [Parameter(Mandatory)] [string] $Method,
        [Parameter(Mandatory)] [string] $ResourceType,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $ResourceLink,
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [object] $Body,
        [hashtable] $Headers = @{}
    )

    $date = [DateTime]::UtcNow.ToString('R', [System.Globalization.CultureInfo]::InvariantCulture)
    $requestHeaders = @{
        'Authorization' = Get-CosmosAuthorization -Verb $Method -ResourceType $ResourceType `
            -ResourceLink $ResourceLink -Date $date -Key $Key
        'x-ms-date'     = $date
        'x-ms-version'  = $script:ApiVersion
    }
    foreach ($name in $Headers.Keys) { $requestHeaders[$name] = $Headers[$name] }

    $parameters = @{
        Uri                  = [Uri]::new($Endpoint, $Path)
        Method               = $Method
        Headers              = $requestHeaders
        Body                 = ($Body | ConvertTo-Json -Depth 10 -Compress)
        ContentType          = 'application/json'
        SkipHttpErrorCheck   = $true
        # Only the emulator's self-signed certificate on this machine is not checked
        SkipCertificateCheck = $Endpoint.IsLoopback
    }
    $response = Invoke-WebRequest @parameters
    if ($response.StatusCode -ge 400 -and $response.StatusCode -ne 409) {
        throw "Cosmos DB answered $($response.StatusCode) to $Method $Path`: $($response.Content)"
    }

    return [int] $response.StatusCode
}

function Get-CosmosContainerBody {
    <# The body of a create-container request for one entry of cosmos-config.json. #>
    param([Parameter(Mandatory)] [object] $Container)

    $body = [ordered] @{
        id           = $Container.id
        partitionKey = [ordered] @{ paths = @($Container.partitionKeyPath); kind = 'Hash'; version = 2 }
    }
    if ($Container.PSObject.Properties.Name -contains 'defaultTtl') { $body.defaultTtl = [int] $Container.defaultTtl }
    # Passed through as the REST API defines it; without one, Cosmos DB indexes every path (ADR 0008)
    if ($Container.PSObject.Properties.Name -contains 'indexingPolicy') {
        $body.indexingPolicy = $Container.indexingPolicy
    }

    return $body
}

function Initialize-CosmosResource {
    <#
    .SYNOPSIS
        Creates the database with shared throughput and each container of the config, when they do not exist.
    .OUTPUTS
        One line per resource: "created" or "exists".
    #>
    param(
        [Parameter(Mandatory)] [Uri] $Endpoint,
        [Parameter(Mandatory)] [string] $Key,
        [Parameter(Mandatory)] [string] $ConfigPath
    )

    $config = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json
    $database = $config.database.id

    $throughput = @{ 'x-ms-offer-throughput' = [string] $config.database.throughput }
    $status = Invoke-CosmosRequest -Endpoint $Endpoint -Key $Key -Method 'POST' -ResourceType 'dbs' -ResourceLink '' `
        -Path 'dbs' -Body @{ id = $database } -Headers $throughput
    Write-Output "database $database`: $(if ($status -eq 409) { 'exists' } else { 'created' })"

    foreach ($container in $config.containers) {
        $status = Invoke-CosmosRequest -Endpoint $Endpoint -Key $Key -Method 'POST' -ResourceType 'colls' `
            -ResourceLink "dbs/$database" -Path "dbs/$database/colls" `
            -Body (Get-CosmosContainerBody -Container $container)
        Write-Output "container $($container.id)`: $(if ($status -eq 409) { 'exists' } else { 'created' })"
    }
}

Export-ModuleMember -Function Get-CosmosAuthorization, Get-CosmosContainerBody, Initialize-CosmosResource
