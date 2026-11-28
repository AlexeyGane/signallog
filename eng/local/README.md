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
