# Local platform

Runs SignalLog on your machine without an Azure subscription (ADR 0016, environment `local`). There are two ways:

- **[F5 on the AppHost](#run-the-whole-chain-with-aspire)** starts the whole chain and a dashboard that shows the path
  of each tick (ADR 0028). Use this one.
- **[Start-LocalPlatform.ps1](#the-platform-without-aspire)** starts only the emulators, for `func start` and for the
  integration tests.

## Run the whole chain with Aspire

`SignalLog.AppHost` starts these resources:

| Resource | What it is | Address |
| --- | --- | --- |
| `ingress`, `adapters`, `ingestion`, `api` | The function apps | ports 7071, 7072, 7073, 7074 |
| `web` | The web UI on the Vite server | `http://localhost:5173` |
| `servicebus`, `servicebus-mssql` | The Service Bus emulator with `servicebus-config.json`, and its SQL Server, in Docker | ports chosen at each start |
| `storage` | Azurite in Docker, the host storage of the function apps | ports chosen at each start |
| `cosmosdb` | The connection string of the Cosmos DB emulator, which runs outside Aspire | `https://localhost:8081` |

### Once per machine

1. Install Docker Desktop 4.37 or later with the WSL 2 engine and at least 8 GB of memory for WSL, the Azure Cosmos DB emulator
   (<https://aka.ms/cosmosdb-emulator>), PowerShell 7 and Visual Studio with the Azure development workload.
2. Install the Aspire CLI, which brings the dashboard and the orchestrator, and Azure Functions Core Tools, which the
   AppHost looks for as `func` on the `PATH`:

   ```powershell
   dotnet tool install --global Aspire.Cli --version 17.0.2
   winget install --exact --id Microsoft.Azure.FunctionsCoreTools
   ```

   Do not install Core Tools with npm: with npm 12 and Node.js 26 the package was installed without `func.exe`
   (AB#107), and it would belong to one version of Node.js only.

3. Trust the development certificate, because the function apps send their telemetry to the dashboard over HTTPS:

   ```powershell
   dotnet dev-certs https --trust
   ```

4. Node.js must be on the `PATH` of Windows, not only in a shell where a version manager such as fnm set it. Start
   Visual Studio again after a change of the `PATH`.

Starting the AppHost accepts the licence terms of the Service Bus emulator and SQL Server for Linux, as the script
does (the links are [below](#start-and-stop)): Aspire passes `ACCEPT_EULA=Y` to both containers.

### Start

1. Stop function apps and a Vite server that still run: the ports above must be free.
2. Run `npm ci` in `src/SignalLog.Web` after every change of `package-lock.json`. The AppHost does not do it.
3. In Visual Studio, right-click **SignalLog.AppHost** in the folder **eng**, choose **Set as Startup Project**, and
   press F5. The first start takes minutes, because Docker downloads the images.

You do not start Docker Desktop or the Cosmos DB emulator yourself: the AppHost starts both when they do not answer. The
dashboard opens after both are ready and the database exists.

The web UI opens in the default browser of Windows when the Query API answers for the first time. To keep it closed, set
`SIGNALLOG_OPEN_WEB` to `false` in `SignalLog.AppHost/Properties/launchSettings.json`; `launchBrowser` there does the
same for the dashboard.

To start Docker and the emulator without the AppHost:

```powershell
pwsh -File eng/local/Start-LocalPlatform.ps1 -DockerOnly
pwsh -File eng/local/Start-LocalPlatform.ps1 -CosmosOnly
```

No `local.settings.json` is needed: the AppHost passes every setting. If the file exists, its other values still apply,
and a value of the AppHost wins over the same name in the file (ADR 0028).

The Service Bus emulator of Aspire is a container of its own, so messages of `Start-LocalPlatform.ps1` do not appear
in it. The Cosmos DB emulator is the same for both ways and keeps its data.

### See the path of a tick

In the dashboard, open **Traces** and filter by the resource `adapters`. A run of the replay adapter is one trace: the
run in `adapters`, the request to `ingress`, the message through Service Bus, and `PersistTick` in `ingestion` with its
operations on Cosmos DB. The span of such an operation shows its request units.

The first traces after a start take 10 to 30 seconds and can be red, although their ticks arrive. The Cosmos DB SDK asks
`169.254.169.254` whether it runs on an Azure virtual machine, which fails outside Azure, and repeats its first requests
when the emulator does not answer within a second. Later traces take 0.1 to 0.2 seconds. The SDK also refreshes the
account every 5 minutes; that request belongs to the first trace, so its duration grows to minutes.

The spans of Service Bus are experimental in the Azure SDK, so their names can change with a version.

### Run the load of the demo modes

The rate of the live demo is `SIGNALLOG_DEMO_TICKS_PER_SECOND` in `SignalLog.AppHost/Properties/launchSettings.json`: 5
as in Azure, 25 for the realistic mode and 80 for the mean of the peak mode (ADR 0026). Do not commit another value.

1. Change the value, start the AppHost with F5 and press **Start live demo** on `http://localhost:5173`. Check in the
   address bar that it is the local page, and that `src/SignalLog.Web/.env.development.local` does not exist: with that
   file the local page starts the demo of prod.
2. Let the demo run for three minutes. The page keeps it running for 10 minutes without activity.
3. Take one full minute of it in UTC, from the second minute on, and wait until ten seconds after its end. Open the Data
   Explorer of the emulator, `https://localhost:8081/_explorer/index.html`, database `signallog`, container `price-ticks`,
   and run this with your minute:

   ```sql
   SELECT VALUE COUNT(1)
   FROM c
   WHERE c.eventTimeUtc >= '2026-12-28T12:01:00.000Z' AND c.eventTimeUtc < '2026-12-28T12:02:00.000Z'
   ```

   The demo sends 60 times the rate, and the timer of the adapter 12 more. A smaller number means that ticks are lost or
   still wait. A larger one means that a tick was created twice, because a tick that is only delivered twice keeps its ID
   and is stored once.

   | Ticks per second | Ticks of a minute | Ticks per envelope |
   | --- | --- | --- |
   | 5 | 312 | 2 |
   | 25 | 1,512 | 7 |
   | 80 | 4,812 | 20 |

4. Look at the queue while the demo runs. Copy the connection string of the resource `servicebus` from the dashboard:

   ```powershell
   $env:SIGNALLOG_SERVICEBUS_CONNECTION = '<connection string>'
   ./eng/messages/Get-TickMessage.ps1 -Environment Local -Queue Active | Measure-Object
   ./eng/messages/Get-TickMessage.ps1 -Environment Local | Measure-Object
   ```

   The first number is that of the waiting ticks and must not grow from call to call. The second is that of the
   dead-letter queue and must be 0.
5. Read the request units in the dashboard: **Traces**, resource `adapters`, a trace of the demo, one `PersistTick`. Its
   spans on `price-ticks` divided by the ticks of the run are the RU per tick of the history; those on `latest-prices`
   are paid once per instrument and run.

The emulators do not show everything. There is no API Management, so its policy, its schema of the envelope and its
limits are not tested. The Service Bus emulator has no credits, so it never slows down. The Cosmos DB emulator is no
measure of time or of throttling. The function apps run on your machine and not on 512 MB. Alerts and managed identities
exist only in Azure.

### When something does not start

| What you see | Reason and fix |
| --- | --- |
| The AppHost stops with `ASPIRE009` | The Aspire CLI is missing or has another version: install it as above |
| A function app fails, and its log says that `func` was not found | Core Tools are not on the `PATH` of Visual Studio: install them, start Visual Studio again |
| The AppHost stops before the dashboard opens, with "The Docker engine did not start" | Open Docker Desktop: it shows the reason, such as terms to accept or an update |
| `servicebus` or `storage` is `RuntimeUnhealthy` | Docker Desktop was closed after the start |
| `web` fails at once | `npm` is not on the `PATH` of Visual Studio, or `npm ci` has not run |
| The AppHost stops before the dashboard opens, with "The Cosmos DB emulator is not ready" | The reason is above that line in the console output; run `pwsh -File eng/local/Start-LocalPlatform.ps1 -CosmosOnly` to repeat the step |
| Everything runs, but the traces are empty | The development certificate is not trusted: `dotnet dev-certs https --trust` |

## The platform without Aspire

The rest of this page is about the script and the function apps without the AppHost.

| Part | Runs as | Address |
| --- | --- | --- |
| Service Bus emulator, topic `price-ticks` with the subscription `persist`, queue `replay-demo` of the live demo | Docker container `signallog-servicebus` | AMQP `localhost:5672`, health `http://localhost:5300/health` |
| SQL Server for the Service Bus emulator | Docker container `signallog-servicebus-sql` | not published on the host |
| Cosmos DB emulator, database `signallog` with the containers `price-ticks`, `latest-prices`, `business-calendars` and `demo` | Windows application | `https://localhost:8081` |
| Azurite (Blob, Queue, Table storage) | Visual Studio component | ports 10000, 10001, 10002 |

## Prerequisites

- Docker Desktop with the WSL 2 engine and at least 8 GB of memory for WSL.
- The Azure Cosmos DB emulator, installed from <https://aka.ms/cosmosdb-emulator>.
- Visual Studio with the Azure development workload, which includes Azurite.
- PowerShell 7.

## Start and stop

```powershell
pwsh -File eng/local/Start-LocalPlatform.ps1
pwsh -File eng/local/Start-LocalPlatform.ps1 -Stop
pwsh -File eng/local/Start-LocalPlatform.ps1 -CosmosOnly
```

`-CosmosOnly` starts only the Cosmos DB emulator, creates its database and loads the reference data, without Docker and
Azurite. The AppHost calls the script this way.

Running the script accepts the licence terms of the
[Service Bus emulator](https://github.com/Azure/azure-service-bus-emulator-installer/blob/main/EMULATOR_EULA.txt) and
[SQL Server for Linux](https://go.microsoft.com/fwlink/?linkid=857698); the script does not ask. On the first run it
prints both links and writes `eng/local/.env` with `ACCEPT_EULA=Y` and a generated SQL password. The file is ignored by
git. Delete it to get a new password; then run `-Stop` first, because the SQL container keeps the old password until
it is recreated.

`-Stop` removes the containers only. The Cosmos DB emulator and Azurite keep running; close them from the tray or
Task Manager when you no longer need them.

## Connection settings

Use these values in `local.settings.json` of the functions and in the adapter settings.

| Setting | Value |
| --- | --- |
| Service Bus | `Endpoint=sb://localhost;SharedAccessKeyName=RootManageSharedAccessKey;SharedAccessKey=SAS_KEY_VALUE;UseDevelopmentEmulator=true;` |
| Cosmos DB | `AccountEndpoint=https://localhost:8081/;AccountKey=C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw==;` |
| Storage | `UseDevelopmentStorage=true` |

These are the published emulator values; they are not secrets and work only on your machine. The Cosmos DB key is
the well-known key that every Windows emulator starts with, as published on Microsoft Learn
(<https://learn.microsoft.com/azure/cosmos-db/emulator#authentication>), so it is written out in the example settings
and in the start script.

## Cosmos DB database and containers

The apps never create Cosmos DB resources (ADR 0008). After the emulator answers, `Start-LocalPlatform.ps1` creates
the database and containers that `cosmos-config.json` declares, through the REST API with the emulator key:

| Resource | Partition key | Time to live |
| --- | --- | --- |
| database `signallog`, 1000 RU/s shared | | |
| container `price-ticks` | `/pk` | 90 days |
| container `latest-prices` | `/instrumentId` | none |
| container `business-calendars` | `/id` | none |

Each container indexes only the paths that its queries filter on (`indexingPolicy` in `cosmos-config.json`), because a
write pays for every indexed path (ADR 0008).

`Measure-IndexCost.ps1` compares the request units of reads and writes under several indexes of `price-ticks` (AB#119).
It uses a database of its own and deletes it. Stop the AppHost first; the help of the script says what each number means.

Then it loads the reference data of `contracts/reference` (ADR 0025): each folder fills the container of the same name,
one document per file, and documents that no file holds any more are deleted. iac.yml does the same in Azure after
the template.

A resource that already exists is left as it is, so the script can run any number of times. To change a container,
for example after a change of `cosmos-config.json`, delete it or the whole database in the Data Explorer
(`https://localhost:8081/_explorer/index.html`) and start the platform again.

## Run the adapter and the ingress

The replay adapter posts ticks to the ingress, and the ingress sends them to the topic `price-ticks` (ADR 0010).
Locally there is no API Management, so the adapter calls the ingress directly; the ingress checks every tick against
the same schema as the gateway.

1. Start the platform with `Start-LocalPlatform.ps1`.
2. Copy `local.settings.example.json` to `local.settings.json` in `src/SignalLog.Ingress` and in
   `src/SignalLog.Adapters`. The copies are ignored by git. The ingress listens on port 7071 at `/v1/ticks`; the
   adapter runs every 10 seconds on port 7072 and posts to the ingress. The adapter reads the calendar
   `uk-business-days` from the emulator to pick the front month of each product, so it needs the `Cosmos__` settings
   of its example file and the reference data that the platform script loads; without the calendar every run fails.
3. Start both function apps: in Visual Studio set both projects as startup projects, or run `func start` in each
   folder with Azure Functions Core Tools.

The ingress answers HTTP 202 for a tick it sent, HTTP 415 for another media type and HTTP 400 with the schema errors
for an invalid tick.

Each sent tick is logged as `Sent tick <event id> of type <type> in trace <trace id>`; the adapter logs the same trace
id (`published 2 price ticks in trace <trace id>`), so the two windows can be matched. The `Id=` in the
`Executing`/`Executed` lines is the invocation id of each function app and does not match across them. Locally each
window is titled with its project name, and the trace id, the id both windows log, is coloured by its value, so it
has the same colour in both windows (terminal escape sequences, shown by Windows Terminal; in Azure the logs stay
plain). To see the
whole event as well, set both logging values in `src/SignalLog.Ingress/local.settings.json` to `Debug` and restart:
`Logging__LogLevel__SignalLog.Ingress` lets the worker write Debug messages, and
`AzureFunctionsJobHost__logging__logLevel__Function.IngestTick.User` lets the host show them. `func start --verbose`
alone adds host and SDK details, not the event.

## Run the ingestion

The ingestion function `PersistTick` reads the subscription `persist` and writes each tick to `price-ticks` and to
`latest-prices` (ADR 0008).

1. Start the platform and the adapter and the ingress as above.
2. Copy `local.settings.example.json` to `local.settings.json` in `src/SignalLog.Ingestion`. The function app runs on
   port 7073.
3. Start it as a third startup project, or with `func start` in its folder.

Each tick is logged as `Stored tick <event id> of <instrument> from envelope <id> in trace <trace id>`, with the same trace id as the
ingress and the adapter; a tick that is already stored is logged as `was already stored`. A message that does not
match the contract goes to the dead-letter queue of `persist` with the schema errors as its reason;
`./eng/messages/Get-TickMessage.ps1 -Environment Local` shows its ticks. The documents are in the Data Explorer, database
`signallog`.

The example settings of both function apps keep only these lines in the window. The host's own lines for each call
(`Executing`, `Trigger Details`, `Executed`) are at Information level under `Function.<name>`. The ingress also logs
each send of the Service Bus client under `Azure.Messaging.ServiceBus` and the HTTP result under
`Microsoft.AspNetCore`, and the ingestion logs the HTTP calls that settle a message under
`System.Net.Http.HttpClient`. All of these are set to `Warning`, so warnings and errors still show. The more specific
`Function.<name>.User` keeps the lines of the function itself, so a copy of the settings needs both lines. To see
everything again, remove the `Warning` values from `local.settings.json`.

## Run the Query API

The Query API reads what the ingestion stored: `GET /v1/prices/latest`,
`GET /v1/instruments/{instrumentId}/bars?interval=1m&limit=120` and, for several instruments at once,
`GET /v1/bars?instrumentIds={instrumentId},{instrumentId}` (ADR 0024). Locally there is no API Management, so
the web UI calls the function app directly.

1. Start the platform, the adapter, the ingress and the ingestion as above, so there are ticks to read.
2. Copy `local.settings.example.json` to `local.settings.json` in `src/SignalLog.Api`. The function app runs on port
   7074 and allows CORS for the Vite server at `http://localhost:5173`.
3. Start it as a fourth startup project, or with `func start` in its folder.

Try it at `http://localhost:7074/v1/prices/latest` and
`http://localhost:7074/v1/instruments/NDEX.TFM.2027-01/bars?interval=1m&limit=10`; take the instrument ID from the
latest prices, because the replay prices the front month, which changes at each roll. Each call is logged with the
request units it used: `Read <n> latest prices of <n> instruments for <n> RU`, or `Read <n> bars of 1m of <instrument>
from <n> documents in <n> partitions for <n> RU`.

The live demo runs locally too: `POST http://localhost:7074/v1/demo/start` takes the lease in the container `demo` and
schedules the first slot on the queue `replay-demo` of the emulator, and the function `ReplayDemo` of the adapter
publishes 5 ticks per second (`Demo__TicksPerSecond` of the adapter, at most 80), packed into envelopes, until the lease ends 3 minutes after
the last start or heartbeat. The timer of the replay adapter runs locally as well and adds 2 ticks every 10 seconds.
`GET http://localhost:7074/v1/demo/status` shows the lease and the quota left today. Locally the page stops its heartbeats
after 10 minutes without activity (`Demo__IdleMinutes`: `LocalValues.cs` of the AppHost, and `local.settings.example.json`
for a run without it; 5 in Azure). An existing `local.settings.json` keeps its own value. To see the end of an unattended
demo sooner, set a smaller number.

The quota counts UTC days and is charged in advance, so a few starts while debugging can spend it. To start again with
full quotas and no lease, delete the state of the demo from the emulator:

```powershell
pwsh -File eng/local/Reset-LiveDemo.ps1
```

The script deletes the document `state` of the container `demo` and nothing else; it refuses any endpoint other than
the emulator on this machine. A chain of replay messages that still runs stops at its next slot.

## Run everything from Visual Studio without Aspire

Visual Studio starts the four function apps and the web UI together, without the dashboard and its traces.

1. Start the platform with `Start-LocalPlatform.ps1`.
2. Copy `local.settings.example.json` to `local.settings.json` in each function app, as above. When a change adds a
   setting to an example file, add it to your copy too, because the copy does not change by itself. Since AB#87 the
   adapter needs `Cosmos__ConnectionString` and `Cosmos__DatabaseName`; without them it stops at start with
   `Set either the app setting Cosmos__ConnectionString or Cosmos__AccountEndpoint, not both.` Since AB#97 the API
   needs `ServiceBus__ConnectionString`, and the adapter `ServiceBus` and `ServiceBus__ConnectionString`, for the
   queue `replay-demo` of the live demo.
3. After you add or change a `local.settings.json`, rebuild the solution (**Build > Rebuild Solution**). Visual Studio
   copies the file to the build output only when it builds the project; a function app without it stops with
   `Worker runtime cannot be 'None'`.
4. Run `npm ci` in `src/SignalLog.Web` after every change of `package-lock.json`. Visual Studio runs `npm run dev`
   with the Node.js of the `PATH` of Windows, so Node.js has to be there, not only in a shell where a version manager
   such as fnm set it.
5. In **Solution > Configure Startup Projects**, choose **Multiple startup projects** and set **Start** for
   SignalLog.Ingress, SignalLog.Adapters, SignalLog.Ingestion, SignalLog.Api and SignalLog.Web. Choose a
   **Debug Target** for each: the profile of the project for a function app, and `localhost (Edge)` or
   `localhost (Chrome)` for the web UI. With an empty Debug Target the debugger did not attach to the worker of a
   function app, and its host stopped after 60 seconds with `Starting worker process failed` and
   `The operation has timed out`.
6. Start with F5. The page opens on `http://localhost:5173`.

`SignalLog.slnx` already marks SignalLog.Web for **Build** and **Deploy** (`<Build />` and `<Deploy />`), which Visual
Studio needs to start the web UI with F5. `dotnet build` of the solution still runs no npm.

The page reads the local function app SignalLog.Api on port 7074 (`.env.development`), so start it first. To use the
Query API and the live demo API of prod, put these two lines into `src/SignalLog.Web/.env.development.local`, which git
ignores, and start the debugging again: Vite reads the file when it starts. Delete the file to use the local app again.
Start live demo then starts the demo of prod and spends its quota.

```text
VITE_QUERY_URL=https://apim-signallog-prod-kftewi.azure-api.net/query/v1
VITE_DEMO_URL=https://apim-signallog-prod-kftewi.azure-api.net/demo/v1
```

The CORS policy of API Management allows the local Vite server, `http://localhost:5173` (`infra/environment/main.bicep`).

In development React runs each effect twice, so the page cancels its first request, also when the browser reloads the
page. The Query API then stops reading, and the debugger breaks on `CosmosOperationCanceledException` as
user-unhandled; when the request is cancelled before the function starts, the host logs `Function invocation cancelled
while waiting for start call` instead. Continue, or clear
**Break when this exception type is user-unhandled** in the Exception Settings of that exception.

## Integration tests

`tests/SignalLog.Ingress.IntegrationTests` sends ticks through the ingress code to the Service Bus emulator and
receives them from the subscription `persist`; it also checks that a tick and an envelope sent twice are delivered
once. The tests skip themselves unless the environment variable `SIGNALLOG_SERVICEBUS_CONNECTION` holds a connection
string, so CI, which has no broker, reports them as skipped:

```powershell
$env:SIGNALLOG_SERVICEBUS_CONNECTION = 'Endpoint=sb://localhost;SharedAccessKeyName=RootManageSharedAccessKey;SharedAccessKey=SAS_KEY_VALUE;UseDevelopmentEmulator=true;'
dotnet test --project tests/SignalLog.Ingress.IntegrationTests
```

The tests only peek at the subscriptions and never receive, so a running adapter can stay on and its ticks stay for
their consumer; the test ticks stay too, until their time to live of 1 hour ends. Unit tests
(`tests/SignalLog.Ingress.Tests`) use a fake sender and need no infrastructure.

`tests/SignalLog.Ingestion.IntegrationTests` writes ticks to the Cosmos DB emulator: a tick is stored once, only a newer
tick replaces the latest price, and racing deliveries leave the newest one. The tests create and use their own
database, `signallog-tests`, and a new instrument per test, so they never touch the data of the local app. They skip
themselves unless `SIGNALLOG_COSMOS_CONNECTION` holds a connection string:

```powershell
$env:SIGNALLOG_COSMOS_CONNECTION = 'AccountEndpoint=https://localhost:8081/;AccountKey=C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw==;'
dotnet test --project tests/SignalLog.Ingestion.IntegrationTests
```

`tests/SignalLog.Api.IntegrationTests` writes ticks with the store of the ingestion into the same test database and
reads them with the Query API: bars hold only last trades, span months back from the newest price, and an unknown
instrument has none. It skips itself on the same condition:

```powershell
dotnet test --project tests/SignalLog.Api.IntegrationTests
```

## What to expect

- The Service Bus emulator creates its entities from `servicebus-config.json` on every start and keeps no messages
  over a restart. To change a topic or a subscription, edit the file and start the platform again.
- The namespace name `sbemulatorns` is fixed by the emulator.
- Messages live at most 1 hour in the emulator, so the topic and the subscriptions use a time to live of 1 hour
  (`PT1H`); the emulator does not start with a longer value.
- The duplicate detection window is 5 minutes (`PT5M`), the longest the emulator accepts. Azure uses 10 minutes
  (ADR 0009), so a test that sends a duplicate later than 5 minutes after the original passes only in Azure.
- The SQL port is not published, so the container does not conflict with a SQL Server already listening on 1433.
- The Cosmos DB emulator keeps its data between restarts. Reset it from its tray menu.

## Troubleshooting

When the Service Bus emulator does not become healthy, the script prints `docker compose ps` and the last log lines.
The most common causes are not enough memory for WSL, and a SQL password that does not meet the SQL Server password
policy in a hand-edited `.env`.
