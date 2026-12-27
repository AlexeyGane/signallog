# SignalLog

Cloud-native, event-driven commodity market data platform on Azure, built with .NET 10.

SignalLog ingests futures prices for crude oil, natural gas and LNG from ICE Futures Europe, ICE Endex and EEX through pluggable adapters, transports them over Azure Service Bus, stores them in Azure Cosmos DB and pushes live updates to a web UI in React with TypeScript.

> The name is an anagram: **OIL + GAS + LNG → SIGNAL LOG**.

## Status

Runs in Azure on synthetic prices. The replay adapter sends ticks through API Management and Service Bus to the ingestion, which stores them in Cosmos DB, and the Query API serves them to the web UI. "Start live demo" on the web UI runs the replay adapter on demand, within a daily quota; between demos it is off, so the web UI shows the last prices it sent and says that they are frozen. Push over SignalR, fault scenarios, invite codes and adapters for licensed sources come next ([ADR 0024](docs/adr/0024-public-demo-and-cost-guard.md)). Decisions are recorded in [docs/adr](docs/adr/README.md).

Web UI: **https://proud-field-04459780f.3.azurestaticapps.net/** (Azure Static Web Apps, [ADR 0016](docs/adr/0016-environments-and-infrastructure-as-code.md)).

Documentation site: **https://alexeygane.github.io/signallog/** (built from `docs/` with Zensical, [ADR 0020](docs/adr/0020-documentation-site.md)).

## Architecture at a glance

```text
Adapters (Functions, timer) ─► API Management ─► Ingress (Functions, HTTP)
   ─► Service Bus topic price-ticks ─► Ingestion (Functions) ─► Cosmos DB
                                      └► live-push ─► SignalR ─► React UI
```

## Repository layout

```text
src/
  SignalLog.Contracts       CloudEvents payloads and identifier rules (ADR 0012)
  SignalLog.Domain          Venue → Product → Contract, sessions, roll rules (ADR 0014, 0017)
  SignalLog.Messaging       Service Bus client shared by the apps that send messages (ADR 0009)
  SignalLog.Observability   Shared OpenTelemetry setup (ADR 0007)
  SignalLog.Store           Cosmos DB documents and client shared by the ingestion and the API (ADR 0008)
  SignalLog.Adapters        func-signallog-adapters  — timer-triggered adapters
  SignalLog.Ingress         func-signallog-ingress   — HTTP → Service Bus behind APIM
  SignalLog.Ingestion       func-signallog-ingestion — persist and live-push subscriptions
  SignalLog.Api             func-signallog-api       — public Query API behind APIM (ADR 0024), later Admin
  SignalLog.Web             web UI: React with TypeScript, built by Vite (ADR 0022)
tests/
  SignalLog.Contracts.Tests
  Fitness/BannedApiProbe    must NOT compile; checked by eng/Test-BannedApi.ps1
```

## Build

Requires the .NET 10 SDK (version pinned in `global.json`).

```powershell
dotnet build SignalLog.slnx
dotnet test --solution SignalLog.slnx
dotnet format SignalLog.slnx --verify-no-changes
./eng/Test-BannedApi.ps1
```

Build rules applied to every project (`Directory.Build.props`): nullable reference types, warnings as errors, .NET analyzers at `latest-recommended`, code style enforced in build, NuGet audit of transitive packages, and banned APIs from `BannedSymbols.txt` reported as errors. Package versions are managed centrally in `Directory.Packages.props`.

### Web UI

`src/SignalLog.Web` is a React project with TypeScript, built by Vite (ADR 0022). It needs Node.js 26 (`.nvmrc`). The page reads the latest prices from the Query API when it opens; a click on an instrument shows its bars in a chart (Lightweight Charts), and the checkboxes of two to four instruments compare them on one chart, as lines in percent of change since the left edge. While the live demo runs and the tab is visible, the page updates by itself: it reads the latest prices every 2 seconds (`VITE_PRICE_POLL_SECONDS` in `src/SignalLog.Web/.env`), and the chart puts each new price into its newest bar, reads the bars again when a new bar starts, those of a comparison in one request for what is new, and keeps the zoom and scroll that the reader chose. After a failed read the page keeps the data that it has; while the demo doesn't run, a button "Try again" makes the read again. The [TypeScript coding standard](docs/standards/typescript.md) says how the code is written and what checks each rule.

The base URLs of the Query API and the live demo API come from `VITE_QUERY_URL` and `VITE_DEMO_URL`. `npm run dev` takes them from `.env.development`, which names the local function app SignalLog.Api on `http://localhost:7074`; it allows `http://localhost:5173`, as the gateway of prod does. The APIs of prod go into `.env.development.local`, which git ignores ([eng/local/README.md](eng/local/README.md)). A build fails without either variable; `web.yml` sets them from the outputs `queryUrl` and `demoUrl` of the stack.

The solution holds the project as `SignalLog.Web.esproj`, so Visual Studio starts it with `npm run dev` and opens the page in the browser of `src/SignalLog.Web/.vscode/launch.json`; without that file Visual Studio cannot start the project. Visual Studio takes Node.js from the `PATH` of Windows, not from a shell where a version manager such as fnm set it. The server stops when port 5173 is taken, because the gateway allows only that origin. `dotnet build` runs neither npm install nor the build script: run `npm ci` once before.

```powershell
Set-Location -LiteralPath src/SignalLog.Web
npm ci
npm run dev              # the page on http://localhost:5173, with the APIs of .env.development
npm run typecheck        # tsc --build over tsconfig.app.json and tsconfig.node.json
npm run lint             # ESLint with type information; a warning fails too
npm run format:check     # Prettier; npm run format rewrites the files
npm test
npm run contracts:check  # the TypeScript types match contracts/schemas; npm run contracts regenerates them
```

## Documentation

- [Architecture Decision Records](docs/adr/README.md)
- [Domain knowledge base](docs/domain/README.md): glossary, domain model, time and delivery rules, tenors and delivery periods, market conventions
- [Requirements](docs/requirements/README.md): non-functional requirements catalogue (`NFR-*` identifiers used by the ADRs)
- [Branching and release standard](docs/standards/branching-and-release.md)
- [Concepts and their sources](docs/standards/concepts-and-sources.md)
- [Documentation standard](docs/standards/documentation.md): structure, writing rules, local preview

## License

[MIT](LICENSE)
