# Local platform

Runs the messaging and storage parts of SignalLog on your machine, so you can run the functions and the adapter
without an Azure subscription (ADR 0016, environment `local`).

| Part | Runs as | Address |
| --- | --- | --- |
| Service Bus emulator, topic `price-ticks` with the subscriptions `persist` and `live-push`, queue `replay-demo` of the live demo | Docker container `signallog-servicebus` | AMQP `localhost:5672`, health `http://localhost:5300/health` |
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
```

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

Each tick is logged as `Stored tick <event id> of <instrument> in trace <trace id>`, with the same trace id as the
ingress and the adapter; a tick that is already stored is logged as `was already stored`. A message that does not
match the contract goes to the dead-letter queue of `persist` with the schema errors as its reason. The documents are
in the Data Explorer, database `signallog`.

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
publishes once per slot until the lease ends 3 minutes after the last start or heartbeat. The timer of the replay
adapter runs locally as well, so the demo adds a second tick per slot while it runs. `GET
http://localhost:7074/v1/demo/status` shows the lease and the quota left today. Locally the page stops its heartbeats
after 1 minute without activity (`Demo__IdleMinutes` in `local.settings.example.json`; 5 in Azure), so the end of an
unattended demo shows within minutes.

The quota counts UTC days and is charged in advance, so a few starts while debugging can spend it. To start again with
full quotas and no lease, delete the state of the demo from the emulator:

```powershell
pwsh -File eng/local/Reset-LiveDemo.ps1
```

The script deletes the document `state` of the container `demo` and nothing else; it refuses any endpoint other than
the emulator on this machine. A chain of replay messages that still runs stops at its next slot.

## Run everything from Visual Studio

Visual Studio starts the four function apps and the web UI together.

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
receives them from the subscriptions `persist` and `live-push`; it also checks that a tick sent twice is delivered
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
