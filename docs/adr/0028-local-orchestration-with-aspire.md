# 0028 — Local orchestration with Aspire

| Field | Value |
|---|---|
| Status | Accepted |
| Date | 2026-12-23 |
| Deciders | Solution Architect, Key Developer *(both roles held by one person — see README)* |
| Supersedes | — |
| Related | [0006](0006-compute-hosting.md), [0007](0007-observability.md), [0008](0008-data-storage.md), [0016](0016-environments-and-infrastructure-as-code.md), [0023](0023-deployment-pipelines.md), [0026](0026-market-activity-model-and-load-targets.md) |
| Traces to | NFR-OPS-01 (end-to-end tracing), NFR-COST-01; Azure Boards Feature "Observability" |

## Context and Problem Statement

A tick crosses four function apps, a broker and a database. To run that chain on a developer machine, the owner started the emulators with a script, kept four copies of `local.settings.json` and chose five startup projects in Visual Studio. The only view of a tick on its way was its trace ID in four console windows. The next stories change the hot path: they pack ticks and raise the rate ([0026](0026-market-activity-model-and-load-targets.md)). They need a place to measure that costs nothing and does not touch `prod`, where a tick writes about 16 KB of telemetry and the daily limit of the logs is 0.1 GB.

The question is: **how does the owner start the whole chain with one action and see the path of a tick, without changing `prod`?**

## Decision Drivers

- D1 — One action: F5 in Visual Studio starts everything, with the debugger attached.
- D2 — One trace per tick, from the adapter to Cosmos DB, on the developer machine.
- D3 — `prod` stays as it is: the deployment, the telemetry and its volume.
- D4 — The local platform behaves like Azure where the code depends on it: the Service Bus topology, and the bulk mode and composite indexes of Cosmos DB.
- D5 — Little to maintain.

## Considered Options

1. Keep the script and the multiple startup projects.
2. Docker Compose for everything, with a separate dashboard for telemetry.
3. Aspire for local runs only.
4. Aspire for local runs and for the deployment.

## Decision Outcome

**Chosen option:** option 3. An AppHost, `eng/local/SignalLog.AppHost`, describes the chain in C# and starts it; its dashboard shows the resources, logs, metrics and traces (D1, D2). Nothing is published through Aspire: `deploy.yml` and Bicep stay the only way to `prod` ([0016](0016-environments-and-infrastructure-as-code.md), [0023](0023-deployment-pipelines.md)) (D3).

Microsoft documents the integration of Azure Functions without a preview notice; only the deployment as a function app through App Service is still marked as a preview,[^ms-functions-aspire] and SignalLog does not use it. The integration supports isolated worker apps on .NET 8 or later whose `Program.cs` uses `FunctionsApplication.CreateBuilder`,[^ms-functions-aspire] which all four apps do.

### What the AppHost starts

| Resource | How | Why |
|---|---|---|
| `ingress`, `adapters`, `ingestion`, `api` | `AddAzureFunctionsProject`, on the ports 7071 to 7074 of their `launchSettings.json` | The README of the integration tells .NET function apps to stay on this method[^aspire-functions-readme] |
| `servicebus` | Emulator in Docker, with [`servicebus-config.json`](https://github.com/AlexeyGane/signallog/blob/main/eng/local/servicebus-config.json) | The same topology as before, in one file |
| `storage` | Azurite in Docker | The host storage of the four apps |
| `cosmosdb` | A connection string | The Cosmos DB emulator for Windows runs outside Aspire |
| `web` | Vite on port 5173 | The API allows only this origin |

**Docker Desktop and the Cosmos DB emulator are prepared before Aspire starts** (D1). The AppHost runs `Start-LocalPlatform.ps1` with `-DockerOnly` and then `-CosmosOnly`: each part starts what does not answer and waits for it, and the second one also creates the database and loads the reference data. The script is not a resource of the AppHost, for two reasons. Aspire checks the container runtime before it starts any resource. And Aspire puts the process of a resource into a Windows job of its own; with PowerShell from the Microsoft Store, Windows refused that in one of two starts ("Access is denied"), and the function apps that waited for the database did not start.

**The Cosmos DB emulator stays the one for Windows** (D4). With the Linux emulator (vNext), the .NET SDK has no bulk mode, range and composite indexes are not available yet, and request units are not implemented.[^ms-cosmos-emulator-linux] The stories about load need the first two, and the third shows what a tick costs.

**Connection strings come from the resources**, as environment variables with the names that the apps already read. A variable of the AppHost overrides the same name in `local.settings.json`,[^ms-functions-aspire] so an old copy of that file does no harm.

**The AppHost is not in `src`.** A push that changes `src/**` deploys the function apps ([0023](0023-deployment-pipelines.md)). In `eng/local`, a change of the AppHost alone deploys nothing. A new version of Aspire is the exception: it changes `Directory.Packages.props`, which builds the function apps too, so they are deployed again with the same content.

<a id="telemetry"></a>
### Telemetry

The function apps call `AddObservability()` from `SignalLog.Observability`, the shared project that [0007](0007-observability.md) planned for this. It registers OpenTelemetry for traces, metrics and logs **only when `OTEL_EXPORTER_OTLP_ENDPOINT` is set**, and Aspire sets that variable. The check matters: without the variable, an OTLP exporter sends to `localhost`,[^otel-otlp-exporter] so an exporter in `prod` would fail on every batch.

*Changed 2026-12-25: in `prod`, where that variable is not set, `AddObservability()` now sends the metrics of SignalLog to Azure Monitor, and nothing else ([0007](0007-observability.md#telemetry-in-prod-revision-1)). A local run is as before and shows the same metrics in the dashboard.*

A project of its own from the template *Service Defaults* was not added:

- The template also adds service discovery, health checks and a retry policy to every `HttpClient`.[^aspire-service-defaults] They would work in `prod` as well and change how the adapter behaves there.
- `SignalLog.Observability` is already referenced by the four apps. The next story, OpenTelemetry in `prod`, adds its exporter in the same place.

Three more settings make the trace complete. The AppHost passes them, so none of them reaches `prod`:

| Setting | Effect |
|---|---|
| `AzureFunctionsJobHost__telemetryMode=OpenTelemetry` | The Functions host exports its telemetry too. Aspire sets it; in `host.json`, where Microsoft documents it,[^ms-functions-opentelemetry] it would also change `prod` |
| `AZURE_EXPERIMENTAL_ENABLE_ACTIVITY_SOURCE=true` | The Service Bus client creates spans; its tracing is still experimental[^azure-sdk-net-diagnostics] |
| `Cosmos__DistributedTracing=true` | The Cosmos DB client creates a span per operation with its request units; the SDK has this off by default[^ms-cosmos-sdk-observability] |

The worker does not instrument ASP.NET Core, because the host already reports each request, and it would appear twice.[^ms-functions-opentelemetry]

**OpenTelemetry stays below version 1.21** while the apps run on .NET 10. From 1.21 on, its packages bring version 11 of `System.Diagnostics.DiagnosticSource`,[^nuget-opentelemetry-api] and the package of each app would then replace that library of the runtime in `prod`. A unit test fails when it happens, and Dependabot does not propose those versions.

### What happens to the earlier tools

- **`Start-LocalPlatform.ps1` stays for now, with the new switches `-DockerOnly` and `-CosmosOnly`.** The AppHost needs both parts. The rest, Docker Compose and Azurite, serves `func start` without Aspire and the integration tests, which need a broker on a fixed port. It is removed when the owner has worked with the AppHost for a few stories and the integration tests take their broker from Aspire.
- **`LocalConsole` stays, but is off under Aspire.** It colours the trace ID in the console windows of `func start`. In exported logs its control characters would become part of the trace ID, and a search for the ID would find nothing. It is removed together with the other part of the script.

### Consequences

- Good, because one F5 replaces the script, the choice of startup projects and the copies of settings.
- Good, because load can be tried on the developer machine without a bill and without using up the log limit of `prod`.
- Good, because `prod` gets no new behaviour: compared with the packages before this change, each app gains eight assemblies of OpenTelemetry (0.8 MB), no existing assembly changes its version, and `host.json` and the function metadata are identical.
- Bad, because the packages of the apps carry code that `prod` does not use until the next story.
- Bad, because the owner's machine needs two more tools: the Aspire CLI, which brings the dashboard and the orchestrator,[^aspire-apphost-sdk] and Azure Functions Core Tools on the `PATH`.
- Bad, because two dependencies of Aspire 17.0.2 have a high severity advisory; the AppHost raises them to the patched versions itself until Aspire does.
- Risk: the spans of Service Bus are experimental and may change (mitigation: they are used only locally; the trace context also travels in the event itself, [0012](0012-message-contract-and-versioning.md)).
- Risk: numbers from a developer machine are not those of Azure (mitigation: the AppHost compares variants, such as packed and single ticks; the load targets are confirmed in `prod`).

### Confirmation

- F5 on `SignalLog.AppHost` brings every resource to *Running*, at each start, and the dashboard shows one trace with spans of `adapters`, `ingress` and `ingestion`, down to Cosmos DB.
- Unit tests: without the variable nothing is registered; with it, the sources on the path of a tick are recorded; the diagnostics library is the one of the runtime.
- After the merge: the apps start in `prod`, and Application Insights gets the same kinds and volume of telemetry per tick as before.
- Review trigger: tests with `Aspire.Hosting.Testing` and Aspire in CI, which this story leaves out; or an integration for Functions that replaces `AddAzureFunctionsProject`.

## Pros and Cons of the Options

### Option 1 — the script and multiple startup projects
- Good, because it exists and works.
- Bad, because there is no view across the apps, and each new setting must be copied by hand into local files.

### Option 2 — Docker Compose for everything
- Good, because one file describes all parts.
- Bad, because function apps in containers lose F5 with the debugger, and the Cosmos DB emulator for Windows does not run in it.

### Option 3 — Aspire for local runs
- Good, because it starts projects, containers and Vite together, and brings the dashboard.
- Bad, because the chain is now described twice: in the AppHost and in Bicep.

### Option 4 — Aspire for the deployment too
- Good, because the chain is described once.
- Bad, because Aspire deploys function apps as containers,[^ms-functions-aspire] while SignalLog runs packages on Flex Consumption ([0006](0006-compute-hosting.md)), and it would replace the pipeline with its what-if and approval ([0016](0016-environments-and-infrastructure-as-code.md)).

## More Information

How to run the chain: [`eng/local/README.md`](https://github.com/AlexeyGane/signallog/blob/main/eng/local/README.md).

[^ms-functions-aspire]: [Microsoft Learn, Azure Functions with Aspire](../references/index.md#ms-functions-aspire).
[^aspire-functions-readme]: [Aspire, Azure Functions hosting integration](../references/index.md#aspire-functions-readme), section Add the integration.
[^ms-cosmos-emulator-linux]: [Microsoft Learn, Linux-based emulator - vNext](../references/index.md#ms-cosmos-emulator-linux), sections Feature support and Limitations.
[^otel-otlp-exporter]: [OpenTelemetry, OTLP Exporter Configuration](../references/index.md#otel-otlp-exporter).
[^aspire-service-defaults]: [Aspire, template of the Service Defaults project](../references/index.md#aspire-service-defaults).
[^ms-functions-opentelemetry]: [Microsoft Learn, Use OpenTelemetry with Azure Functions](../references/index.md#ms-functions-opentelemetry).
[^azure-sdk-net-diagnostics]: [Azure SDK for .NET, Diagnostics samples](../references/index.md#azure-sdk-net-diagnostics), section Enabling experimental tracing features.
[^ms-cosmos-sdk-observability]: [Microsoft Learn, Azure Cosmos DB SDK observability](../references/index.md#ms-cosmos-sdk-observability), section Get started.
[^nuget-opentelemetry-api]: [NuGet, OpenTelemetry.Api 1.21.0](../references/index.md#nuget-opentelemetry-api), Dependencies.
[^aspire-apphost-sdk]: [Aspire, Migrating off Aspire.AppHost.Sdk](../references/index.md#aspire-apphost-sdk), section 3.
