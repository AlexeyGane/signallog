<#
.SYNOPSIS
    AB#97: restores the files of the live demo from the draft branch and publishes them (branch mode).
.DESCRIPTION
    Run from D:\src\SignalLog on feature/AB97-live-demo.
    -Restore only writes the files into the working copy from origin/claude/AB97-live-demo.
    Without -Restore the script runs the solution check (with the Cosmos DB tests when the emulator answers on
    https://localhost:8081), the checks of the job web of ci.yml, then Invoke-Change: signed commit, pull request,
    CI, your review and merge, iac.yml (with your approval of its what-if), functions.yml, web.yml once more by hand
    (its run on the merge fails, because the stack has no demoUrl before iac.yml), and the result checks, which start
    the live demo on prod once. It never merges or closes the work item.
#>
[CmdletBinding()]
param([switch] $Restore)

$ErrorActionPreference = 'Stop'
$draft = 'origin/claude/AB97-live-demo'
$staging = 'D:\src\_staging\live-demo'

$files = [ordered]@{
    '.github/workflows/ci.yml' = @('829c1ebfaf53575e1a34002a86f32fbf9a9acc0f', '714eb7d30eec62fb9710010fbf0b4b76c6519c37')
    '.github/workflows/web.yml' = @('3c82a5912fdd5018148cc4caca684d6f1a351262', '8f8cf01019fda6b5fb60c2d6deb2ff2c1fbbba17')
    'README.md' = @('e79b3c9f66057cddf34696f077cf302bb5803e33', '8e2ed9209bf39078ab9dc9540fcd1c6ee78ae873')
    'contracts/README.md' = @('c13c1365463d9cd920d7ca3c9b1f49ae07d0b8f3', '9a95a6a1f2356af19f48f854828525136caa66a0')
    'contracts/openapi/demo-v1.json' = @($null, '39edc24182c886b54d2236ab980937038cf2cb2e')
    'contracts/samples/demo/status/v1/valid-running.json' = @($null, '23f8c4ffe0bd3e282a678e88a9bebe90b49532c1')
    'contracts/samples/demo/status/v1/valid-spent.json' = @($null, '2d40da8dadf7c3ef7adf2af42cf8b3e4178d0d49')
    'contracts/schemas/demo/status/v1.json' = @($null, '68c65ec9b95fd479b1d087a23c2aed8d5fd9127c')
    'docs/adr/0024-public-demo-and-cost-guard.md' = @('f43898e6209361fdf6f18f54dee68b2796927e4e', '1045286aeab5f43152413306547cfffa64301fca')
    'docs/references/index.md' = @('3688b01efbd6156a527169108bff85277aa395c5', '312499451f0646a279dfb7686e747f9355376ca0')
    'eng/azure-devops/boards.settings.psd1' = @('f97b66ad049c7f962ad4a5120b236e2f4e404bb2', '8e5f24939f77f928100602662ef35b8e40b7902b')
    'eng/azure/Set-LiveDemo.ps1' = @($null, '2c3b5492a3be9028d96ef730a942c01bef74efc4')
    'eng/local/README.md' = @('b8c9c68f799dac74938d1d26a98870675c3dc40b', '7bf79cb3a0dbbef0c5dacc1293677dc38e7a18d5')
    'eng/local/Reset-LiveDemo.ps1' = @($null, 'e56d159dfdf96852b38b88d1f938d14e80c5cf04')
    'eng/local/SignalLog.Cosmos.psm1' = @('0950f50e470e19f01f7fff80c06fb84a148d7fb2', '4e40b5e2c18e39df7c16c025d097fc8d0fd49c36')
    'eng/local/cosmos-config.json' = @('a2646e5d769cac3e96dfc81e28d7604473c8e28b', 'fa4903d8b74bbd2c4b90564284ca18d5845731a7')
    'eng/local/servicebus-config.json' = @('c3c13b93dde6ee4929f374e325193c360065be16', 'c7180ee451bd3b3b5cf620f17913f5cf15c42e0e')
    'eng/scripts/tests/SignalLog.Azure.Tests.ps1' = @('a325fba04b2bb712ff3bc6234eb7652ab3aec84e', 'b3ba3b0835fb189e14045f47481b6db7267e280b')
    'eng/scripts/tests/SignalLog.LocalPlatform.Tests.ps1' = @('7bca7217cb334d7122a8be66fe2bd1bad0b7f157', 'c11dcc51bd03fb7fafcbe88a26aad207dc152357')
    'infra/README.md' = @('b1b38fe8238d27985fd5ab55196695aec768029b', '15ccbcd24b87cd813c8a4fac8032ff1010ba1daf')
    'infra/environment/main.bicep' = @('cb2d832be3e56351dc99e89996cb400b4fb3bd04', 'a17ba2c245446383a289073103b7a2cdb91ef680')
    'infra/environment/modules/database.bicep' = @('1698c9b81852ca539987f6c94320da38186e5f82', '290e055b8682784d3511e35b6f27e869e1e68e8e')
    'infra/environment/modules/demo-api.bicep' = @($null, 'fe6cf181166f21c1535fad83e2c76de587aa2a3c')
    'infra/environment/modules/demo-policy.xml' = @($null, 'b6a6be96937194124157dd50d40722af574e37cc')
    'infra/environment/modules/function-app.bicep' = @('7318610b65ab7b69d68cc1567ebb2cece3c17865', '00e76ec68f71359d25c198a810c7568a0934adc9')
    'infra/environment/modules/messaging.bicep' = @('98df1f9765f1bf0d7a902498cfdb7c896e59dd5e', '9359371275109fb6fbddfcaf607a2e7df2033d07')
    'src/SignalLog.Adapters.Core/IDemoLeaseSource.cs' = @($null, '8b6cd031b0234bc6ea7837ee179f35cb58269a4e')
    'src/SignalLog.Adapters.Core/ReplayDemoStep.cs' = @($null, '51143ddbb4a6422be826a42743352ab6e593e010')
    'src/SignalLog.Adapters/AppSettings.cs' = @('9e37fda6863bfff52b4234e87cd35eaf4e568993', '560ad66c28bcf1ef325db2c8fac471d2dbc12ba5')
    'src/SignalLog.Adapters/DemoSwitch.cs' = @($null, '5c30c4a2c15dea428328863d7867186666e76226')
    'src/SignalLog.Adapters/LogEvents.cs' = @('ed059c1fc1e6698579f90a951d54368eb4de1d04', '830b6a3029d77fb3b382d3f50438bb7f19e7a41b')
    'src/SignalLog.Adapters/Program.cs' = @('8684ada253c1b323d63796eda22b0fca8fe41d81', 'adf4e79d2716efdce66d783f0b32ddf2b1ff1b42')
    'src/SignalLog.Adapters/ReplayDemo.cs' = @($null, '60adbfd280f5bc1adc64d999789ea91a1e0ffbae')
    'src/SignalLog.Adapters/SignalLog.Adapters.csproj' = @('fa14e69115384f6bd22141c525e6830d1b56555b', 'ee0352844b295c89aba95a13ac5ed39f919fd5ef')
    'src/SignalLog.Adapters/StoreDemoLeaseSource.cs' = @($null, 'd14a080beb1170d99cd203221537998d5e71999e')
    'src/SignalLog.Adapters/local.settings.example.json' = @('2051fac7b3109513dd94ee5bf7e8914f5557d45d', '0cc32fad3ecc9519efcb9ec045808e1b16d800d8')
    'src/SignalLog.Api.Core/DemoLeases.cs' = @($null, 'b60620a6b861a752c20ce9390ea8a9a079359006')
    'src/SignalLog.Api.Core/DemoOptions.cs' = @($null, 'dc377850f90cca63aa97efb90f591930b5420a82')
    'src/SignalLog.Api.Core/DemoOutcome.cs' = @($null, '320428ae9ec276acaaaf2afb51002aba89f98435')
    'src/SignalLog.Api.Core/DemoResult.cs' = @($null, '501aec5e16557ffca6c0519bc976a7f0f83d68d5')
    'src/SignalLog.Api/AppSettings.cs' = @('c63f4f5d74f3d68af05e57cbceb43cc2ac2d14a8', 'cf57fd699855a08e322475ccf7afaf55c9adab6b')
    'src/SignalLog.Api/DemoAnswers.cs' = @($null, '9063462dde9d990ad00081f8545580d64a4b1534')
    'src/SignalLog.Api/GetDemoStatus.cs' = @($null, '77e9c675bd66329786d038b9367cd8665f176e60')
    'src/SignalLog.Api/HeartbeatDemo.cs' = @($null, '32292f3dcbadb06ef9b8b05d1feea03f3a833e68')
    'src/SignalLog.Api/LogEvents.cs' = @('57d25b4258fb0c8ca72b0d34a0ce03ea4847291f', '928e874d30e719b15a32383017d6d996a324d557')
    'src/SignalLog.Api/Program.cs' = @('f662b484f4dd6c81598de736d3d40870cc33ad5c', 'c675a5da3baef5e39cbad80cd2a758900120889b')
    'src/SignalLog.Api/SignalLog.Api.csproj' = @('50f6711094b36082a6d988b8cf49252a727f7101', '1e487dc069765b38fc952d61816817317ed6b433')
    'src/SignalLog.Api/StartDemo.cs' = @($null, '733203c6848c8034490a1e107b558a434bd26071')
    'src/SignalLog.Api/local.settings.example.json' = @('d37bb90e79e7ce97a8ceff1a06a57f299f85efb7', 'f9d3fdda5f74ea054f3a45fc8f029106030e9ecb')
    'src/SignalLog.Contracts/DemoRoutes.cs' = @($null, 'e7e6847ac325a5aa180f42c34c11df2e649f7c06')
    'src/SignalLog.Contracts/DemoStatusResponse.cs' = @($null, '8535db98ef487cb0d9477690c6e5105ad0d4e8bc')
    'src/SignalLog.Contracts/IReplaySlotScheduler.cs' = @($null, '3dfd9ce3d2fdb96dbf19fc7df3e1222c329e0fc3')
    'src/SignalLog.Contracts/ReplayDemoSlots.cs' = @($null, 'c330d8ae4299bdb6dc475a6cea36c77bc0ed43f0')
    'src/SignalLog.Contracts/ServiceBusEntities.cs' = @('9c2a8738e0be9995da7eb3dc256bbecaf4b6a72c', 'b926ec828b995d817cf923c8f4626812eedecea4')
    'src/SignalLog.Store/CosmosDemoStateStore.cs' = @($null, 'a602393dd3d685db4d0908eb36b5c5fbde3c9689')
    'src/SignalLog.Store/CosmosResources.cs' = @('bb5c9869c10fce962eca710c8ac7e044c6c1d223', 'edb7b4eb5a14a7d8f4b31b96cda42bb8e2c1ea90')
    'src/SignalLog.Store/DemoStateDocument.cs' = @($null, '59cb115b16a88f65ff399936be6746e303dabae2')
    'src/SignalLog.Store/DemoStateRead.cs' = @($null, 'cfdee4626adf5fa87aa0837df1f4ade0f09dd3e1')
    'src/SignalLog.Store/IDemoStateStore.cs' = @($null, 'd4408d532dc0be093ec170957dfefeae3d8baf1d')
    'src/SignalLog.Store/ServiceBusReplaySlotScheduler.cs' = @($null, 'e0425e01e90de8f41b6b93d8856c6682f702acf2')
    'src/SignalLog.Store/SignalLog.Store.csproj' = @('7976fbcf8ad7e8d7aebef649643f1c836eebb49f', 'b563b50f99d95eabb0735bec0a8c862d513d545e')
    'src/SignalLog.Web/.env.development' = @('0443a5dc2247304846d9af6663cf35a3fc7cd56a', '3734261d8694784cc182e0f682a79b9bd3c2bf07')
    'src/SignalLog.Web/scripts/generate-contracts.mjs' = @('8d9a543da979fd2b5d93310b77f2629ab9ce5ebe', 'cdeb345c2c90f824e5eeedf7aa513154e8c20ad6')
    'src/SignalLog.Web/src/App.test.tsx' = @('1c46485a66d2214a9b2f50f41039742bb40109ca', '579b74a997abcd938b649bf0d9b3073befbda5ce')
    'src/SignalLog.Web/src/App.tsx' = @('b5207625e36f568d2da1f4040bc743625c3abece', 'f7d84d1e6863c9a58201bbe08d561d7c3262462f')
    'src/SignalLog.Web/src/DemoPanel.test.tsx' = @($null, '69f21e53121912d6873a93e1900a7053e951e417')
    'src/SignalLog.Web/src/DemoPanel.tsx' = @($null, 'de105f07774c4e151904d41ef6988e50a2ec2c92')
    'src/SignalLog.Web/src/PriceChart.tsx' = @('40d9ae759e2bec828092322b3edebf9878a3ba79', '465d038d87cc5e7424ad4daf2e893409890c1506')
    'src/SignalLog.Web/src/app.css' = @('65955bccffa31b833e6756a7a0a2412b39271aa5', 'bcf7ea250245965e4983d102e841144d1a1b6672')
    'src/SignalLog.Web/src/bars.test.ts' = @('46864a792c786c65805bd01b35cf32b40771d384', 'cab61d9302b4e2ce526dbbfaecdc8e9adc3f6eeb')
    'src/SignalLog.Web/src/bars.ts' = @('bf99b87d4d97cfc6b69ee04d908506ad544fcf5e', '1542b3e83512379fdf47a05be82ee44dab5e07b1')
    'src/SignalLog.Web/src/contracts/demo-status-v1.ts' = @($null, '869fd5ea9b5b0bbbbc7048ff02f5db1e367a778d')
    'src/SignalLog.Web/src/demoApi.test.ts' = @($null, '6a39fedf5486b56d0cc8e7677bf45baf7413409c')
    'src/SignalLog.Web/src/demoApi.ts' = @($null, '279d01a61db8c9056e5728f6c936bd15c11bcfc6')
    'src/SignalLog.Web/src/fixture.ts' = @('ad99ed7654139e0de553ca422a7e0e1d50b838cc', '3cd047b53d308c3b08291494de1393b278a85922')
    'src/SignalLog.Web/src/liveDemo.test.ts' = @($null, '8ad0600894f3dd3dfe8fc9fd0c0ebfa71df3eb6d')
    'src/SignalLog.Web/src/liveDemo.ts' = @($null, '1030b2c828484fd36dfb6c254f0b75d5fa9c202a')
    'src/SignalLog.Web/src/main.tsx' = @('ea64712543f77b1540641e76b292d8fb0dbb01fd', '8c9937bf190953425135f4a5f5fb49bb7e244ced')
    'src/SignalLog.Web/src/useLiveDemo.ts' = @($null, '9d1c3adee828360f240c17950aa093a513ae1216')
    'src/SignalLog.Web/src/vite-env.d.ts' = @('7c4f877b3a8952de4bdf8864ff2baf755434344d', 'c0dd581e1b4d194b59a02f9ced59941708e6f63b')
    'src/SignalLog.Web/vite.config.ts' = @('b580af82e461a7cb378ff7ef9ddad542b94513a0', '4f30b8c2ec995877bea84da793905a35b4a8a074')
    'tests/SignalLog.Adapters.Tests/ReplayDemoStepTests.cs' = @($null, '468896b0506b6a9d78bb6e94be3af5b14d35affc')
    'tests/SignalLog.Adapters.Tests/ServiceBusReplaySlotSchedulerTests.cs' = @($null, '949d12441f7ddb1a2137ef82cc6c1943eb2cb213')
    'tests/SignalLog.Api.Tests/DemoLeasesTests.cs' = @($null, 'dac4eebd2b813280283d8c4af78dc2f4c46df2dc')
    'tests/SignalLog.Api.Tests/FakeDemoStateStore.cs' = @($null, 'd9c24dd2e4167af9580eec7b6dd1469b8773d159')
    'tests/SignalLog.Api.Tests/SignalLog.Api.Tests.csproj' = @('0524db90e8ad7dc30b9aacad7978d7d6d0f13c01', '6c2de362943fa05b4b39fce205ed4731a24dd7d8')
    'tests/SignalLog.Contracts.Tests/DemoContractTests.cs' = @($null, '31d3df4e867f0aa241f86df96fa04ba67713cff0')
    'tests/SignalLog.Contracts.Tests/ReplayDemoSlotsTests.cs' = @($null, '24aac809978511bb15bf36367c779eba7eed5625')
}

# Files of an earlier version of this draft (two schedulers of the replay slots, now one in SignalLog.Store): a
# working copy restored from that version still has them, and the change must not carry them
$obsolete = @(
    'src/SignalLog.Adapters.Core/IReplaySlotScheduler.cs'
    'src/SignalLog.Adapters/ServiceBusReplaySlotScheduler.cs'
    'src/SignalLog.Api.Core/IReplayDemoTrigger.cs'
    'src/SignalLog.Api/ServiceBusReplayDemoTrigger.cs'
)

if ($Restore) {
    git fetch origin claude/AB97-live-demo
    if ($LASTEXITCODE -ne 0) { throw 'git fetch failed' }
    foreach ($path in $obsolete) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path; Write-Host "    - removed $path" }
    }
    # Only the files that differ from this change, so edits already in the working copy stay
    # A new file that is not there yet has no blob; git hash-object would print an error for it
    $stale = @($files.Keys | Where-Object { -not (Test-Path -LiteralPath $_) -or "$(git hash-object -- $_)".Trim() -ne $files[$_][1] })
    if ($stale) {
        git restore --source=$draft --worktree -- @($stale)
        if ($LASTEXITCODE -ne 0) { throw 'git restore failed' }
    }
    $wrong = foreach ($path in $files.Keys) {
        $actual = "$(git hash-object -- $path)".Trim()
        if ($actual -ne $files[$path][1]) { "${path}: $actual" }
    }
    if ($wrong) { $wrong | ForEach-Object { Write-Host "    - $_" -ForegroundColor Red }; throw 'Some files differ from this change.' }
    Write-Host "Restored $($stale.Count) files; all $($files.Count) match this change. Read them, then run the script without -Restore." -ForegroundColor Green
    return
}

Import-Module -Name '.\eng\scripts\SignalLog.Change.psm1' -Force
Initialize-ChangeContext -Staging $staging | Out-Null

# The Cosmos DB tests of the ingestion and of the Query API skip themselves without a connection (eng/local/README.md);
# with the emulator running, the solution check runs them too
$cosmos = $false
try {
    $cosmos = (Invoke-WebRequest -Uri 'https://localhost:8081/_explorer/emulator.pem' -UseBasicParsing -TimeoutSec 5 -SkipCertificateCheck).StatusCode -eq 200
}
catch { $cosmos = $false }
if ($cosmos) {
    $env:SIGNALLOG_COSMOS_CONNECTION = 'AccountEndpoint=https://localhost:8081/;AccountKey=C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw==;'
    Write-Host 'Cosmos DB emulator answers: the solution check runs the Cosmos DB tests.' -ForegroundColor Green
}
else {
    Write-Host 'Cosmos DB emulator does not answer on https://localhost:8081: its tests skip themselves.' -ForegroundColor Yellow
}

$check = Invoke-SolutionCheck
if (-not $check.Passed) { throw "Solution check failed at $($check.Failed -join ', ')." }

# The job web of ci.yml, which Invoke-SolutionCheck does not run
$web = [ordered]@{
    'npm ci'                  = @('ci')
    'npm audit'               = @('audit', '--audit-level=high')
    'npm run contracts:check' = @('run', 'contracts:check')
    'npm run typecheck'       = @('run', 'typecheck')
    'npm run lint'            = @('run', 'lint')
    'npm run format:check'    = @('run', 'format:check')
    'npm test'                = @('test')
}
Push-Location -LiteralPath (Join-Path -Path 'src' -ChildPath 'SignalLog.Web')
try {
    foreach ($name in $web.Keys) {
        Write-Host "==> Web check: $name" -ForegroundColor Cyan
        & npm @($web[$name])
        if ($LASTEXITCODE -ne 0) { throw "Web check failed at $name." }
    }
    # As ci.yml: any addresses of the right form, so that the build has them; dist stays out of git
    Write-Host '==> Web check: vite build' -ForegroundColor Cyan
    $env:VITE_QUERY_URL = 'https://query.example.invalid/query/v1'
    $env:VITE_DEMO_URL = 'https://demo.example.invalid/demo/v1'
    try { & npx vite build } finally { Remove-Item -Path Env:VITE_QUERY_URL, Env:VITE_DEMO_URL }
    if ($LASTEXITCODE -ne 0) { throw 'Web check failed at vite build.' }
}
finally { Pop-Location }

$cosmosItem = if ($cosmos) { 'with the Cosmos DB tests on the emulator' } else { 'without the Cosmos DB tests (emulator off)' }

Invoke-Change -Change @{
    FromWorkingTree = $true
    Story           = 97
    Branch          = 'feature/AB{id}-live-demo'
    Title           = 'feat(api): start the live demo from the web UI within the quota of the bare link AB#{id}'
    Files           = $files
    Evidence        = @{ Items = "<li>Solution check on Kampuhter $($cosmosItem): build, $($check.Tests), format, banned API, tooling ($($check.Tooling)).</li><li>Job web of ci.yml on Kampuhter: npm ci, audit, contract types, typecheck, lint, format, Vitest, vite build.</li><li>In the cloud before the draft branch: dotnet test 345 (12 Cosmos DB tests skipped), Vitest 73, Pester 406, bicep lint and build.</li>" }
    CommitBody      = @'
A visitor starts the replay adapter from the web UI, within the quota
of the bare link (30 minutes per UTC day) and the global cap (60), as
ADR 0024 decides. Everyone with the link shares one lease in the
container demo; a heartbeat once a minute from a visible tab whose
visitor is active keeps it for 3 more minutes, at most 60 minutes. The
lease is paid in advance up to its end, with a write conditional on the
ETag, so a spent quota ends the demo whatever the heartbeats.

No timer runs while nobody watches: the function ReplayDemo of the
adapters runs once per message of the queue replay-demo and schedules
the next slot of 10 seconds while the lease lasts. The message ID names
the slot, so duplicate detection keeps one message per slot, and the
API schedules the next slot on every start and heartbeat. No anonymous
endpoint writes to Azure Resource Manager. Set-LiveDemo.ps1 is the kill
switch. The page polls only the latest prices: the chart puts the price
of the selected instrument into its newest bar, reads the bars again
when a new bar starts and keeps the zoom that the reader chose. The
web UI stops its heartbeats after the idle time that the status gives,
the app setting Demo__IdleMinutes (5; 1 locally), and
eng/local/Reset-LiveDemo.ps1 resets the quotas in the emulator. ADR
0024 gets revision 1.
'@
    PrBody          = @'
Before: the replay adapter ran only when the owner turned it on by hand, so a visitor of the web UI saw frozen prices and could not see the system work.

After: the page has a button "Start live demo". It runs the replay adapter for everyone with the link, shows the demo time left today, and reads the prices every 10 seconds while the demo runs and the tab is visible. The chart puts each new price into its newest bar, reads the bars again only when a new bar starts and keeps the zoom and scroll that the reader chose. After 5 minutes without activity the page stops its heartbeats and offers to resume, so an unattended tab spends at most 8 minutes. The demo stops 3 minutes after the last heartbeat, after 60 minutes, or when the quota of the bare link (30 minutes per UTC day) or the global cap (60) is spent. The owner turns it off at once with eng/azure/Set-LiveDemo.ps1.

How: the Query API app gets three operations under demo/v1 on the gateway (status, start, heartbeat), described in contracts/openapi/demo-v1.json and answered with contracts/schemas/demo/status/v1.json. DemoLeases keeps one document in the new Cosmos DB container demo and writes it conditionally on its ETag. The adapters get a function on the new Service Bus queue replay-demo: each message runs the replay once and schedules the next slot while the lease lasts; the message ID names the slot, so duplicate detection keeps one message per slot. The roles are scoped to the queue and to the container. The idle time is the app setting Demo__IdleMinutes, which the status tells the web UI as idleAfterSeconds. eng/local/Reset-LiveDemo.ps1 deletes the state of the demo in the emulator, and refuses any other endpoint. ADR 0024 revision 1 records the chain of messages, the shared lease, the first quota of 30 minutes, the polling of latest prices only, the idle time of 5 minutes and the app settings.

Resolved AB#{id}
'@
    Workflow        = 'iac.yml'
    ResultChecks    = {
        $checks = [ordered]@{}
        $sha = "$(git rev-parse origin/main)".Trim()

        # The code of the apps and the site: functions.yml of the merge, and web.yml once more, now that the stack
        # names demoUrl (its run on the merge read the stack before iac.yml and failed)
        $functionsOk = $false
        try { Wait-Deployment -Sha $sha -Workflow 'functions.yml' | Out-Null; $functionsOk = $true } catch { Write-Warning $_ }
        $checks["functions.yml deployed $($sha.Substring(0, 7))"] = $functionsOk
        gh workflow run web.yml --ref main --repo AlexeyGane/signallog | Out-Null
        Start-Sleep -Seconds 15
        $webRun = gh run list --repo AlexeyGane/signallog --workflow web.yml --event workflow_dispatch --limit 1 --json databaseId,url,headSha | ConvertFrom-Json | Select-Object -First 1
        $webOk = $false
        if ($webRun -and $webRun.headSha -eq $sha) {
            $conclusion = Wait-WorkflowRun -Run ([pscustomobject]@{ Id = $webRun.databaseId; Url = $webRun.url }) -Workflow 'web.yml'
            $webOk = $conclusion -eq 'success'
        }
        $checks['web.yml run by hand on main succeeded'] = $webOk
        Start-Sleep -Seconds 30

        $outputs = (az stack group show --name 'stack-signallog-prod' --resource-group 'rg-signallog-prod' --query 'outputs' --output json) -join "`n" | ConvertFrom-Json
        $queryUrl = $outputs.queryUrl.value
        $demoUrl = $outputs.demoUrl.value
        $origin = "https://$($outputs.webApp.value.hostName)"

        # The site: its page script has the button and calls this live demo API
        $page = Invoke-WebRequest -Uri "$origin/?check=$([DateTime]::UtcNow.Ticks)" -UseBasicParsing -Headers @{ 'Cache-Control' = 'no-cache' }
        $script = [regex]::Match($page.Content, 'src="(/assets/[^"]+\.js)"').Groups[1].Value
        $bundle = if ($script) { (Invoke-WebRequest -Uri "$origin$script" -UseBasicParsing).Content } else { '' }
        $checks['Site: the page script has the button Start live demo'] = [bool] ($bundle -and $bundle.Contains('Start live demo'))
        $checks["Site: the page script calls $demoUrl"] = [bool] ($demoUrl -and $bundle -and $bundle.Contains($demoUrl))

        # Plain values, not script blocks: a script block that Invoke-ResultCheck runs loses the variables of this one.
        # The demo answers 200, 403 and 409 with the status; SkipHttpErrorCheck keeps the body of each
        $call = {
            param([string] $Method, [string] $Path)
            $r = Invoke-WebRequest -Uri "$demoUrl/$Path" -Method $Method -UseBasicParsing -SkipHttpErrorCheck -Headers @{ Origin = $origin }
            [pscustomobject]@{ Code = [int] $r.StatusCode; Status = ($r.Content | ConvertFrom-Json -DateKind String); Cors = "$($r.Headers['Access-Control-Allow-Origin'])" }
        }.GetNewClosure()
        $newestReplay = {
            $prices = @(((Invoke-WebRequest -Uri "$queryUrl/prices/latest" -UseBasicParsing).Content | ConvertFrom-Json -DateKind String).prices | Where-Object sourceKind -EQ 'REPLAY')
            $newest = "$(@($prices | Sort-Object -Property eventTimeUtc -Descending | Select-Object -First 1).eventTimeUtc)"
            if ($newest) { [DateTimeOffset]::Parse($newest) } else { [DateTimeOffset]::MinValue }
        }.GetNewClosure()

        $status = & $call 'GET' 'status'
        $checks["Demo API: status answers HTTP 200 to the origin $origin"] = $status.Code -eq 200 -and $status.Cors -eq $origin
        $checks["Demo API: the demo is on, with $($status.Status.secondsLeftToday) seconds left today"] = [bool] ($status.Status.enabled -and $status.Status.secondsLeftToday -gt 0)
        $checks['Demo API: the status gives the idle time of 300 seconds'] = $status.Status.idleAfterSeconds -eq 300

        # Start once, then wait for a replay price newer than the start: the chain of messages runs
        $startedAt = [DateTimeOffset]::UtcNow
        $start = & $call 'POST' 'start'
        $checks['Demo API: start answers HTTP 200 and the demo runs'] = $start.Code -eq 200 -and [bool] $start.Status.running
        $fresh = $false
        for ($i = 0; $i -lt 18 -and -not $fresh; $i++) {
            Start-Sleep -Seconds 10
            $fresh = (& $newestReplay) -gt $startedAt
        }
        $checks['Query API: a replay price newer than the start arrives within 3 minutes'] = $fresh

        $beat = & $call 'POST' 'heartbeat'
        $checks['Demo API: heartbeat answers HTTP 200 and moves the end'] = $beat.Code -eq 200 -and [bool] $beat.Status.running
        $ends = if ($beat.Status.endsUtc) { [DateTimeOffset]::Parse($beat.Status.endsUtc) } else { [DateTimeOffset]::UtcNow }

        # No more heartbeats: the lease ends, the status says so, and no replay price comes after one more slot
        $wait = [Math]::Max(0, ($ends - [DateTimeOffset]::UtcNow).TotalSeconds) + 30
        Write-Host "    . waiting $([int] $wait) seconds for the lease to end at $($ends.ToString('HH:mm:ss')) UTC" -ForegroundColor DarkGray
        Start-Sleep -Seconds $wait
        $after = & $call 'GET' 'status'
        $checks['Demo API: the demo stopped when its lease ended'] = $after.Code -eq 200 -and -not [bool] $after.Status.running
        $late = & $newestReplay
        $checks["Query API: no replay price after the end plus one slot (newest $($late.ToString('HH:mm:ss')) UTC)"] = $late -le $ends.AddSeconds(20)
        $late2 = & $call 'POST' 'heartbeat'
        $checks['Demo API: a heartbeat after the end answers HTTP 409'] = $late2.Code -eq 409
        $checks
    }
}
