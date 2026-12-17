<#
.SYNOPSIS
    Compares the desired GitHub settings (repository.settings.psd1) with GitHub and applies the difference.

.DESCRIPTION
    Get-SettingsDrift is pure: it takes the desired state and the GitHub API answers and returns one row per
    difference, so it is tested without GitHub. Get-GitHubState and Set-GitHubState call gh; they go through
    Invoke-GhApi so tests can mock them. Only the keys listed in the desired state are managed.
#>

Set-StrictMode -Version Latest

# --- Comparison (pure, tested) ---------------------------------------------------

function Get-SettingProperty {
    # Value of a key on a hashtable or a property on an object from ConvertFrom-Json; $null when absent
    param($Object, [string] $Name)
    if ($null -eq $Object) { return $null }
    if ($Object -is [System.Collections.IDictionary]) { if ($Object.Contains($Name)) { return , $Object[$Name] } else { return $null } }
    $property = $Object.PSObject.Properties[$Name]
    if ($property) { return , $property.Value }
    return $null
}

function Test-IsList($Value) {
    return ($Value -is [System.Collections.IList]) -and -not ($Value -is [string])
}

function Test-SettingsMatch {
    <#
    .SYNOPSIS
        True when Actual contains Desired: every desired key has an equal value; actual may have more keys.
        Lists match when they have the same length and every desired element matches a different actual
        element, in any order.
    #>
    param($Desired, $Actual)
    if ($Desired -is [System.Collections.IDictionary]) {
        if ($null -eq $Actual) { return $false }
        foreach ($key in $Desired.Keys) {
            if (-not (Test-SettingsMatch -Desired $Desired[$key] -Actual (Get-SettingProperty $Actual $key))) { return $false }
        }
        return $true
    }
    if (Test-IsList $Desired) {
        # @( if ... ) collects the elements whatever comes back: nothing, one object or a list
        $actualList = [object[]] @(if ($null -ne $Actual) { $Actual })
        if (@($Desired).Count -ne $actualList.Length) { return $false }
        $used = [System.Collections.Generic.HashSet[int]]::new()
        foreach ($d in $Desired) {
            $found = $false
            for ($i = 0; $i -lt $actualList.Length; $i++) {
                if (-not $used.Contains($i) -and (Test-SettingsMatch -Desired $d -Actual $actualList[$i])) { [void] $used.Add($i); $found = $true; break }
            }
            if (-not $found) { return $false }
        }
        return $true
    }
    if ($null -eq $Desired) { return $null -eq $Actual }
    if ($null -eq $Actual) { return $false }
    return ([string] $Desired) -eq ([string] $Actual)
}

function Format-SettingValue($Value) {
    if ($null -eq $Value) { return '(absent)' }
    if ($Value -is [string] -or $Value -is [bool] -or $Value -is [ValueType]) { return [string] $Value }
    return (ConvertTo-Json -InputObject $Value -Depth 10 -Compress)
}

function New-DriftRow([string] $Area, [string] $Name, $Desired, $Actual) {
    return [pscustomobject]@{ Area = $Area; Name = $Name; Desired = (Format-SettingValue $Desired); Actual = (Format-SettingValue $Actual) }
}

function Get-SettingsDrift {
    <#
    .SYNOPSIS
        One row (Area, Name, Desired, Actual) per difference between the desired state and GitHub.
    .PARAMETER Actual
        @{ Repository = <GET repos/x>; Workflow = <GET actions/permissions/workflow>; Pages = <GET pages>;
           ActionsPermissions = <GET actions/permissions>;
           ActionsPolicies = @(<GET actions/policies/{id}> for every Actions policy of the repository);
           Rulesets = @(<GET rulesets/{id}> for every ruleset);
           Environments = @(<GET environments> entries, each with branch_policies: the names of its policies,
                            reviewers: the user IDs of its required reviewers, and prevent_self_review) }
    #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Desired, [Parameter(Mandatory)] [System.Collections.IDictionary] $Actual)
    $rows = [System.Collections.Generic.List[object]]::new()

    if ($Desired['Settings']) {
        foreach ($key in $Desired['Settings'].Keys) {
            $a = Get-SettingProperty $Actual['Repository'] $key
            if (-not (Test-SettingsMatch $Desired['Settings'][$key] $a)) { $rows.Add((New-DriftRow 'Settings' $key $Desired['Settings'][$key] $a)) }
        }
    }
    if ($Desired['SecurityAndAnalysis']) {
        $sa = Get-SettingProperty $Actual['Repository'] 'security_and_analysis'
        foreach ($key in $Desired['SecurityAndAnalysis'].Keys) {
            $a = Get-SettingProperty (Get-SettingProperty $sa $key) 'status'
            if (-not (Test-SettingsMatch $Desired['SecurityAndAnalysis'][$key] $a)) { $rows.Add((New-DriftRow 'SecurityAndAnalysis' $key $Desired['SecurityAndAnalysis'][$key] $a)) }
        }
    }
    if ($Desired['WorkflowPermissions']) {
        foreach ($key in $Desired['WorkflowPermissions'].Keys) {
            $a = Get-SettingProperty $Actual['Workflow'] $key
            if (-not (Test-SettingsMatch $Desired['WorkflowPermissions'][$key] $a)) { $rows.Add((New-DriftRow 'WorkflowPermissions' $key $Desired['WorkflowPermissions'][$key] $a)) }
        }
    }
    if ($Desired['ActionsPermissions']) {
        foreach ($key in $Desired['ActionsPermissions'].Keys) {
            $a = Get-SettingProperty $Actual['ActionsPermissions'] $key
            if (-not (Test-SettingsMatch $Desired['ActionsPermissions'][$key] $a)) { $rows.Add((New-DriftRow 'ActionsPermissions' $key $Desired['ActionsPermissions'][$key] $a)) }
        }
    }
    if ($Desired['Pages']) {
        foreach ($key in $Desired['Pages'].Keys) {
            $a = Get-SettingProperty $Actual['Pages'] $key
            if (-not (Test-SettingsMatch $Desired['Pages'][$key] $a)) { $rows.Add((New-DriftRow 'Pages' $key $Desired['Pages'][$key] $a)) }
        }
    }
    foreach ($environment in @($Desired['Environments'])) {
        if (-not $environment) { continue }
        $area = "Environment $($environment['name'])"
        $live = @($Actual['Environments']) |
            Where-Object { $_ -and (Get-SettingProperty $_ 'name') -eq $environment['name'] } | Select-Object -First 1
        if (-not $live) { $rows.Add((New-DriftRow $area '(environment)' 'present' $null)); continue }
        $policy = Get-SettingProperty $live 'deployment_branch_policy'
        if (-not (Test-SettingsMatch $environment['deployment_branch_policy'] $policy)) {
            $rows.Add((New-DriftRow $area 'deployment_branch_policy' $environment['deployment_branch_policy'] $policy))
        }
        # A function returns a list as one object, so it is kept in a variable before it is enumerated
        $liveBranches = Get-SettingProperty $live 'branch_policies'
        $branches = @($liveBranches | Where-Object { $_ } | Sort-Object)
        $wantedBranches = @($environment['branch_policies'] | Sort-Object)
        if (($branches -join ',') -ne ($wantedBranches -join ',')) {
            $rows.Add((New-DriftRow $area 'branch_policies' ($wantedBranches -join ', ') ($branches -join ', ')))
        }
        $liveReviewers = Get-SettingProperty $live 'reviewers'
        $reviewers = @($liveReviewers | Where-Object { $_ } | Sort-Object)
        $wantedReviewers = @($environment['reviewers'] | Where-Object { $_ } | Sort-Object)
        if (($reviewers -join ',') -ne ($wantedReviewers -join ',')) {
            $rows.Add((New-DriftRow $area 'reviewers' ($wantedReviewers -join ', ') ($reviewers -join ', ')))
        }
        $selfReview = Get-SettingProperty $live 'prevent_self_review'
        $wantedSelfReview = $environment['prevent_self_review']
        if ($wantedReviewers.Count -gt 0 -and -not (Test-SettingsMatch $wantedSelfReview $selfReview)) {
            $rows.Add((New-DriftRow $area 'prevent_self_review' $wantedSelfReview $selfReview))
        }
    }
    foreach ($ruleset in @($Desired['Rulesets'])) {
        if (-not $ruleset) { continue }
        $area = "Ruleset $($ruleset['name'])"
        $live = @($Actual['Rulesets']) | Where-Object { $_ -and (Get-SettingProperty $_ 'name') -eq $ruleset['name'] } | Select-Object -First 1
        if (-not $live) { $rows.Add((New-DriftRow $area '(ruleset)' 'present' $null)); continue }
        foreach ($key in @('target', 'enforcement', 'conditions', 'bypass_actors')) {
            if ($ruleset.Contains($key)) {
                $a = Get-SettingProperty $live $key
                if (-not (Test-SettingsMatch $ruleset[$key] $a)) { $rows.Add((New-DriftRow $area $key $ruleset[$key] $a)) }
            }
        }
        $liveRules = Get-SettingProperty $live 'rules'
        foreach ($rule in @($ruleset['rules'])) {
            $match = $liveRules | Where-Object { $_ -and (Get-SettingProperty $_ 'type') -eq $rule['type'] } | Select-Object -First 1
            if (-not $match) { $rows.Add((New-DriftRow $area "rules.$($rule['type'])" 'present' $null)); continue }
            if ($rule.Contains('parameters')) {
                $liveParameters = Get-SettingProperty $match 'parameters'
                foreach ($key in $rule['parameters'].Keys) {
                    $a = Get-SettingProperty $liveParameters $key
                    if (-not (Test-SettingsMatch $rule['parameters'][$key] $a)) { $rows.Add((New-DriftRow $area "rules.$($rule['type']).$key" $rule['parameters'][$key] $a)) }
                }
            }
        }
        $wanted = @($ruleset['rules'] | ForEach-Object { $_['type'] })
        foreach ($liveRule in $liveRules) {
            $type = Get-SettingProperty $liveRule 'type'
            if ($type -and $type -notin $wanted) { $rows.Add((New-DriftRow $area "rules.$type" $null 'present')) }
        }
    }
    foreach ($policy in @($Desired['ActionsPolicies'])) {
        if (-not $policy) { continue }
        $area = "ActionsPolicy $($policy['name'])"
        $live = @($Actual['ActionsPolicies']) | Where-Object { $_ -and (Get-SettingProperty $_ 'name') -eq $policy['name'] } | Select-Object -First 1
        if (-not $live) { $rows.Add((New-DriftRow $area '(policy)' 'present' $null)); continue }
        foreach ($key in @('enforcement', 'conditions', 'rules')) {
            if ($policy.Contains($key)) {
                $a = Get-SettingProperty $live $key
                if (-not (Test-SettingsMatch $policy[$key] $a)) { $rows.Add((New-DriftRow $area $key $policy[$key] $a)) }
            }
        }
    }
    return , $rows.ToArray()
}

function ConvertTo-RulesetBody {
    <# The request body for POST/PUT rulesets: the desired ruleset as JSON. #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Ruleset)
    return ConvertTo-Json -InputObject $Ruleset -Depth 12
}

# --- GitHub (mocked in tests) ---------------------------------------------------

function Invoke-GhApi {
    <# gh api; returns the parsed JSON. With -Body the JSON is sent through a temporary file (--input). #>
    param([Parameter(Mandatory)] [string] $Path, [string] $Method = 'GET', [string] $Body)
    $arguments = @('api', '-X', $Method, $Path, '-H', 'Accept: application/vnd.github+json')
    $file = $null
    if ($Body) {
        $file = [IO.Path]::GetTempFileName()
        Set-Content -LiteralPath $file -Value $Body -Encoding utf8NoBOM
        $arguments += @('--input', $file)
    }
    try {
        $out = & gh @arguments
        if ($LASTEXITCODE -ne 0) { throw "gh api -X $Method $Path failed: $out" }
    }
    finally { if ($file) { Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue } }
    if ($out) { return ($out -join "`n") | ConvertFrom-Json }
    return $null
}

function Get-GitHubState {
    param([Parameter(Mandatory)] [string] $Repository)
    $list = @(Invoke-GhApi -Path "repos/$Repository/rulesets")
    return @{
        Repository   = Invoke-GhApi -Path "repos/$Repository"
        Workflow     = Invoke-GhApi -Path "repos/$Repository/actions/permissions/workflow"
        Pages        = Invoke-GhApi -Path "repos/$Repository/pages"
        ActionsPermissions = Invoke-GhApi -Path "repos/$Repository/actions/permissions"
        ActionsPolicies    = @(Get-GitHubActionsPolicy -Repository $Repository)
        Rulesets     = @($list | Where-Object { $_ } |
                ForEach-Object { Invoke-GhApi -Path "repos/$Repository/rulesets/$($_.id)" })
        Environments = @(Get-GitHubEnvironment -Repository $Repository)
    }
}

function Get-GitHubActionsPolicy {
    <# Every Actions policy of the repository with its conditions and rules: the list answer has neither. #>
    param([Parameter(Mandatory)] [string] $Repository)
    $list = Invoke-GhApi -Path "repos/$Repository/actions/policies"
    $policies = Get-SettingProperty $list 'policies'
    foreach ($entry in @($policies | Where-Object { $_ })) {
        Invoke-GhApi -Path "repos/$Repository/actions/policies/$($entry.id)"
    }
}

function Get-DeploymentBranchPolicy {
    <# The deployment branch policies of an environment: id and name of each. #>
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Environment)
    $answer = Invoke-GhApi -Path "repos/$Repository/environments/$Environment/deployment-branch-policies"
    $policies = Get-SettingProperty $answer 'branch_policies'
    return @($policies | Where-Object { $_ })
}

function Get-GitHubEnvironment {
    <#
    .SYNOPSIS
        The environments of the repository, each with branch_policies: the names of its deployment branch policies.
    .DESCRIPTION
        Policies exist only when the environment admits custom branches, so they are read only then.
    #>
    param([Parameter(Mandatory)] [string] $Repository)
    $answer = Invoke-GhApi -Path "repos/$Repository/environments"
    $environments = Get-SettingProperty $answer 'environments'
    foreach ($environment in @($environments | Where-Object { $_ })) {
        $policy = Get-SettingProperty $environment 'deployment_branch_policy'
        $names = @()
        if ($policy -and (Get-SettingProperty $policy 'custom_branch_policies')) {
            $names = @(Get-DeploymentBranchPolicy -Repository $Repository -Environment $environment.name |
                    ForEach-Object { $_.name })
        }
        # The required reviewers are one of the protection rules: the user IDs and whether one may approve one's own run
        $rules = Get-SettingProperty $environment 'protection_rules'
        $reviewRule = @($rules | Where-Object { $_ -and (Get-SettingProperty $_ 'type') -eq 'required_reviewers' }) |
            Select-Object -First 1
        $reviewerIds = @()
        $selfReview = $null
        if ($reviewRule) {
            $entries = Get-SettingProperty $reviewRule 'reviewers'
            $reviewerIds = @($entries | Where-Object { $_ } | ForEach-Object { $_.reviewer.id })
            $selfReview = Get-SettingProperty $reviewRule 'prevent_self_review'
        }
        [pscustomobject]@{
            name                     = $environment.name
            deployment_branch_policy = $policy
            branch_policies          = $names
            reviewers                = $reviewerIds
            prevent_self_review      = $selfReview
        }
    }
}

function Set-GitHubState {
    <# Applies the areas that have drift. Each area is sent whole (only its managed keys). #>
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Desired,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Actual,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Drift
    )
    $repo = $Desired['Repository']
    $areas = @($Drift | ForEach-Object { $_.Area } | Select-Object -Unique)
    if ('Settings' -in $areas) {
        Invoke-GhApi -Method PATCH -Path "repos/$repo" -Body (ConvertTo-Json -InputObject $Desired['Settings'] -Depth 5) | Out-Null
        Write-Host '    ~ repository settings' -ForegroundColor Green
    }
    if ('SecurityAndAnalysis' -in $areas) {
        $sa = @{}
        foreach ($key in $Desired['SecurityAndAnalysis'].Keys) { $sa[$key] = @{ status = $Desired['SecurityAndAnalysis'][$key] } }
        Invoke-GhApi -Method PATCH -Path "repos/$repo" -Body (ConvertTo-Json -InputObject @{ security_and_analysis = $sa } -Depth 5) | Out-Null
        Write-Host '    ~ security and analysis' -ForegroundColor Green
    }
    if ('WorkflowPermissions' -in $areas) {
        Invoke-GhApi -Method PUT -Path "repos/$repo/actions/permissions/workflow" -Body (ConvertTo-Json -InputObject $Desired['WorkflowPermissions'] -Depth 5) | Out-Null
        Write-Host '    ~ workflow permissions' -ForegroundColor Green
    }
    if ('ActionsPermissions' -in $areas) {
        Invoke-GhApi -Method PUT -Path "repos/$repo/actions/permissions" -Body (ConvertTo-Json -InputObject $Desired['ActionsPermissions'] -Depth 5) | Out-Null
        Write-Host '    ~ actions permissions' -ForegroundColor Green
    }
    if ('Pages' -in $areas) {
        Invoke-GhApi -Method PUT -Path "repos/$repo/pages" -Body (ConvertTo-Json -InputObject $Desired['Pages'] -Depth 5) | Out-Null
        Write-Host '    ~ pages' -ForegroundColor Green
    }
    foreach ($environment in @($Desired['Environments'])) {
        if (-not $environment -or "Environment $($environment['name'])" -notin $areas) { continue }
        $name = $environment['name']
        $wantedReviewers = @($environment['reviewers'] | Where-Object { $_ })
        $settings = @{
            deployment_branch_policy = $environment['deployment_branch_policy']
            reviewers                = @($wantedReviewers | ForEach-Object { @{ type = 'User'; id = $_ } })
        }
        if ($wantedReviewers.Count -gt 0) {
            $settings['prevent_self_review'] = [bool] $environment['prevent_self_review']
        }
        $path = "repos/$repo/environments/$name"
        Invoke-GhApi -Method PUT -Path $path -Body (ConvertTo-Json -InputObject $settings -Depth 5) | Out-Null
        # Branch policies exist only when the environment admits custom branches; otherwise there is nothing to sync
        $branchPolicy = $environment['deployment_branch_policy']
        $custom = $branchPolicy -and $branchPolicy['custom_branch_policies']
        $policies = if ($custom) { @(Get-DeploymentBranchPolicy -Repository $repo -Environment $name) } else { @() }
        foreach ($branch in @($environment['branch_policies'])) {
            if ($branch -notin @($policies | ForEach-Object { $_.name })) {
                $policyBody = ConvertTo-Json -InputObject @{ name = $branch; type = 'branch' }
                Invoke-GhApi -Method POST -Path "$path/deployment-branch-policies" -Body $policyBody | Out-Null
            }
        }
        foreach ($live in $policies) {
            if ($live.name -notin @($environment['branch_policies'])) {
                Invoke-GhApi -Method DELETE -Path "$path/deployment-branch-policies/$($live.id)" | Out-Null
            }
        }
        Write-Host "    ~ environment $name" -ForegroundColor Green
    }
    foreach ($policy in @($Desired['ActionsPolicies'])) {
        if (-not $policy -or "ActionsPolicy $($policy['name'])" -notin $areas) { continue }
        $live = @($Actual['ActionsPolicies']) | Where-Object { $_ -and (Get-SettingProperty $_ 'name') -eq $policy['name'] } | Select-Object -First 1
        $body = ConvertTo-Json -InputObject $policy -Depth 10
        if ($live) { Invoke-GhApi -Method PUT -Path "repos/$repo/actions/policies/$($live.id)" -Body $body | Out-Null }
        else { Invoke-GhApi -Method POST -Path "repos/$repo/actions/policies" -Body $body | Out-Null }
        Write-Host "    ~ actions policy $($policy['name'])" -ForegroundColor Green
    }
    foreach ($ruleset in @($Desired['Rulesets'])) {
        if (-not $ruleset -or "Ruleset $($ruleset['name'])" -notin $areas) { continue }
        $live = @($Actual['Rulesets']) | Where-Object { $_ -and (Get-SettingProperty $_ 'name') -eq $ruleset['name'] } | Select-Object -First 1
        $body = ConvertTo-RulesetBody -Ruleset $ruleset
        if ($live) { Invoke-GhApi -Method PUT -Path "repos/$repo/rulesets/$($live.id)" -Body $body | Out-Null }
        else { Invoke-GhApi -Method POST -Path "repos/$repo/rulesets" -Body $body | Out-Null }
        Write-Host "    ~ ruleset $($ruleset['name'])" -ForegroundColor Green
    }
}

Export-ModuleMember -Function 'Test-SettingsMatch', 'Get-SettingsDrift', 'ConvertTo-RulesetBody', 'Get-GitHubState',
    'Set-GitHubState', 'Get-GitHubEnvironment'
