# Local platform

Runs the messaging and storage parts of SignalLog on your machine, so you can run the functions and the adapter
without an Azure subscription (ADR 0016, environment `local`).

| Part | Runs as | Address |
| --- | --- | --- |
| Service Bus emulator, topic `price-ticks` with the subscriptions `persist` and `live-push` | Docker container `signallog-servicebus` | AMQP `localhost:5672`, health `http://localhost:5300/health` |
| SQL Server for the Service Bus emulator | Docker container `signallog-servicebus-sql` | not published on the host |
| Cosmos DB emulator | Windows application | `https://localhost:8081` |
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
| Cosmos DB | `AccountEndpoint=https://localhost:8081/;AccountKey=<the well-known emulator key from the Data Explorer>` |
| Storage | `UseDevelopmentStorage=true` |

These are the published emulator values; they are not secrets and work only on your machine.

## Run the adapter and the ingress

The replay adapter posts ticks to the ingress, and the ingress sends them to the topic `price-ticks` (ADR 0010).
Locally there is no API Management, so the adapter calls the ingress directly; the ingress checks every tick against
the same schema as the gateway.

1. Start the platform with `Start-LocalPlatform.ps1`.
2. Copy `local.settings.example.json` to `local.settings.json` in `src/SignalLog.Ingress` and in
   `src/SignalLog.Adapters`. The copies are ignored by git. The ingress listens on port 7071 at `/v1/ticks`; the
   adapter runs every 10 seconds on port 7072 and posts to the ingress.
3. Start both function apps: in Visual Studio set both projects as startup projects, or run `func start` in each
   folder with Azure Functions Core Tools.

The ingress answers `202` for a tick it sent, `415` for another media type and `400` with the schema errors for an
invalid tick.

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
