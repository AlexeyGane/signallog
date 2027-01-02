#Requires -Version 7.2
<#
.SYNOPSIS
    Creates the Cosmos DB database and containers of ADR 0008 in the local emulator, from cosmos-config.json, and
    loads the reference data of ADR 0025 from contracts/reference.

.DESCRIPTION
    The apps never create Cosmos DB resources; in Azure they come from the infrastructure code, and locally
    Start-LocalPlatform.ps1 calls Initialize-CosmosResource. A database or container that already exists is left as
    it is, also when its settings differ from the config: delete it in the Data Explorer to create it again.

    Sync-CosmosReferenceData makes each reference container a copy of its folder under contracts/reference: locally
    with the master key of the emulator, in Azure from iac.yml with a Microsoft Entra token of the deploy identity
    (eng/azure/Import-ReferenceData.ps1). The module talks to the REST API, so it needs no SDK.
#>

Set-StrictMode -Version Latest

$script:ApiVersion = '2018-12-31'

function Get-CosmosAuthorization {
    <#
    .SYNOPSIS
        The Authorization header value of a request signed with a master key [ms-cosmos-rest-auth]:
        https://learn.microsoft.com/rest/api/cosmos-db/access-control-on-cosmosdb-resources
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

function Send-CosmosRequest {
    <#
    .SYNOPSIS
        Sends one request signed with the master key or with a Microsoft Entra token; returns the response.
    .DESCRIPTION
        A Microsoft Entra token goes in the Authorization header as type=aad [ms-cosmos-rest-auth]; it needs a
        data-plane role of the identity on the resource. The caller decides which status codes are errors.
        [ms-cosmos-rest-auth]: https://learn.microsoft.com/rest/api/cosmos-db/access-control-on-cosmosdb-resources
    #>
    param(
        [Parameter(Mandatory)] [Uri] $Endpoint,
        [string] $Key,
        [string] $AccessToken,
        [Parameter(Mandatory)] [string] $Method,
        [Parameter(Mandatory)] [string] $ResourceType,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $ResourceLink,
        [Parameter(Mandatory)] [string] $Path,
        [object] $Body,
        [hashtable] $Headers = @{},
        # The text of a document may hold characters outside ASCII, such as the apostrophe of GOV.UK
        [string] $ContentType = 'application/json; charset=utf-8'
    )

    if ([string]::IsNullOrEmpty($Key) -eq [string]::IsNullOrEmpty($AccessToken)) {
        throw 'Pass either the master key or a Microsoft Entra access token.'
    }
    $date = [DateTime]::UtcNow.ToString('R', [System.Globalization.CultureInfo]::InvariantCulture)
    $authorization = if ($Key) {
        Get-CosmosAuthorization -Verb $Method -ResourceType $ResourceType -ResourceLink $ResourceLink -Date $date `
            -Key $Key
    }
    else {
        [Uri]::EscapeDataString("type=aad&ver=1.0&sig=$AccessToken")
    }
    $requestHeaders = @{
        'Authorization' = $authorization
        'x-ms-date'     = $date
        'x-ms-version'  = $script:ApiVersion
    }
    foreach ($name in $Headers.Keys) { $requestHeaders[$name] = $Headers[$name] }

    $parameters = @{
        Uri                  = [Uri]::new($Endpoint, $Path)
        Method               = $Method
        Headers              = $requestHeaders
        SkipHttpErrorCheck   = $true
        # Only the emulator's self-signed certificate on this machine is not checked
        SkipCertificateCheck = $Endpoint.IsLoopback
    }
    if ($null -ne $Body) {
        $parameters.Body = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 10 -Compress }
        $parameters.ContentType = $ContentType
    }

    return Invoke-WebRequest @parameters
}

function Invoke-CosmosRequest {
    <# Sends one request signed with the master key; returns the status code: the caller decides on HTTP 409. #>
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

    $response = Send-CosmosRequest -Endpoint $Endpoint -Key $Key -Method $Method -ResourceType $ResourceType `
        -ResourceLink $ResourceLink -Path $Path -Body $Body -Headers $Headers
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

function Get-ReferenceDocument {
    <#
    .SYNOPSIS
        The documents of each reference container: one folder per container under contracts/reference, one JSON
        file per document, named by its ID. The folder schemas holds the JSON Schemas and is not a container.
    .OUTPUTS
        One object per file: Container, Id and Json (the text of the file).
    #>
    param([Parameter(Mandatory)] [string] $Folder)

    foreach ($directory in Get-ChildItem -LiteralPath $Folder -Directory | Sort-Object -Property Name) {
        if ($directory.Name -eq 'schemas') { continue }
        foreach ($file in Get-ChildItem -LiteralPath $directory.FullName -Filter '*.json' -File | Sort-Object Name) {
            $json = Get-Content -LiteralPath $file.FullName -Raw
            $id = ($json | ConvertFrom-Json).id
            if ($id -ne $file.BaseName) { throw "$($file.Name) holds the document '$id': name the file by its ID." }
            [pscustomobject]@{ Container = $directory.Name; Id = $id; Json = $json }
        }
    }
}

function Sync-CosmosReferenceData {
    <#
    .SYNOPSIS
        Makes each reference container a copy of its folder under contracts/reference (ADR 0025).
    .DESCRIPTION
        Every file is upserted as one document whose partition key is its ID; documents that no file holds any more
        are deleted. Pass the master key of the emulator, or a Microsoft Entra token of an identity with a data role
        on the containers.
    .OUTPUTS
        One line per document: "<container>/<id>: upserted" or "<container>/<id>: deleted".
    #>
    param(
        [Parameter(Mandatory)] [Uri] $Endpoint,
        [string] $Key,
        [string] $AccessToken,
        [Parameter(Mandatory)] [string] $Database,
        [Parameter(Mandatory)] [string] $Folder
    )

    $auth = if ($Key) { @{ Key = $Key } } else { @{ AccessToken = $AccessToken } }
    $documents = @(Get-ReferenceDocument -Folder $Folder)
    foreach ($group in $documents | Group-Object -Property Container) {
        $link = "dbs/$Database/colls/$($group.Name)"
        foreach ($document in $group.Group) {
            $headers = @{
                'x-ms-documentdb-is-upsert'    = 'True'
                'x-ms-documentdb-partitionkey' = (ConvertTo-Json -InputObject @($document.Id) -Compress)
            }
            $response = Send-CosmosRequest -Endpoint $Endpoint @auth -Method 'POST' -ResourceType 'docs' `
                -ResourceLink $link -Path "$link/docs" -Body $document.Json -Headers $headers
            if ($response.StatusCode -ge 400) {
                $what = "the upsert of $($group.Name)/$($document.Id)"
                throw "Cosmos DB answered $($response.StatusCode) to $what`: $($response.Content)"
            }
            Write-Output "$($group.Name)/$($document.Id): upserted"
        }

        $wanted = @($group.Group.Id)
        foreach ($id in Get-CosmosDocumentId -Endpoint $Endpoint @auth -Link $link) {
            if ($wanted -contains $id) { continue }
            $headers = @{ 'x-ms-documentdb-partitionkey' = (ConvertTo-Json -InputObject @($id) -Compress) }
            $response = Send-CosmosRequest -Endpoint $Endpoint @auth -Method 'DELETE' -ResourceType 'docs' `
                -ResourceLink "$link/docs/$id" -Path "$link/docs/$id" -Headers $headers
            if ($response.StatusCode -ge 400 -and $response.StatusCode -ne 404) {
                $what = "the delete of $($group.Name)/$id"
                throw "Cosmos DB answered $($response.StatusCode) to $what`: $($response.Content)"
            }
            Write-Output "$($group.Name)/$id`: deleted"
        }
    }
}

function Remove-CosmosDocument {
    <#
    .SYNOPSIS
        Deletes one document of a container signed with the master key; true when it was deleted, false when there
        was none.
    .PARAMETER PartitionKey
        The value of the partition key of the document; the ID where the container is keyed by ID.
    #>
    param(
        [Parameter(Mandatory)] [Uri] $Endpoint,
        [Parameter(Mandatory)] [string] $Key,
        [Parameter(Mandatory)] [string] $Database,
        [Parameter(Mandatory)] [string] $Container,
        [Parameter(Mandatory)] [string] $Id,
        [Parameter(Mandatory)] [string] $PartitionKey
    )

    $link = "dbs/$Database/colls/$Container/docs/$Id"
    $headers = @{ 'x-ms-documentdb-partitionkey' = (ConvertTo-Json -InputObject @($PartitionKey) -Compress) }
    $response = Send-CosmosRequest -Endpoint $Endpoint -Key $Key -Method 'DELETE' -ResourceType 'docs' `
        -ResourceLink $link -Path $link -Headers $headers
    if ($response.StatusCode -eq 404) { return $false }
    if ($response.StatusCode -ge 400) {
        throw "Cosmos DB answered $($response.StatusCode) to the delete of $Container/$Id`: $($response.Content)"
    }

    return $true
}

function Get-CosmosDocumentId {
    <# The IDs of all documents of a container, page by page, with a query across its partitions. #>
    param(
        [Parameter(Mandatory)] [Uri] $Endpoint,
        [string] $Key,
        [string] $AccessToken,
        [Parameter(Mandatory)] [string] $Link
    )

    $auth = if ($Key) { @{ Key = $Key } } else { @{ AccessToken = $AccessToken } }
    $query = @{ query = 'SELECT c.id FROM c'; parameters = @() }
    $continuation = $null
    do {
        $headers = @{
            'x-ms-documentdb-isquery'                    = 'True'
            'x-ms-documentdb-query-enablecrosspartition' = 'True'
        }
        if ($continuation) { $headers['x-ms-continuation'] = $continuation }
        $response = Send-CosmosRequest -Endpoint $Endpoint @auth -Method 'POST' -ResourceType 'docs' `
            -ResourceLink $Link -Path "$Link/docs" -Body $query -Headers $headers -ContentType 'application/query+json'
        if ($response.StatusCode -ge 400) {
            throw "Cosmos DB answered $($response.StatusCode) to the query of $Link`: $($response.Content)"
        }
        foreach ($document in ($response.Content | ConvertFrom-Json).Documents) { Write-Output $document.id }
        $continuation = @($response.Headers['x-ms-continuation'])[0]
    } while ($continuation)
}

Export-ModuleMember -Function Get-CosmosAuthorization, Send-CosmosRequest, Get-CosmosContainerBody, `
    Initialize-CosmosResource, Get-ReferenceDocument, Sync-CosmosReferenceData, Remove-CosmosDocument
