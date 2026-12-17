# SignalLog

Cloud-native, event-driven commodity market data platform on Azure, built with .NET 10.

SignalLog ingests futures prices for crude oil, natural gas and LNG from ICE Futures Europe, ICE Endex and EEX through pluggable adapters, transports them over Azure Service Bus, stores them in Azure Cosmos DB and pushes live updates to a web UI in React with TypeScript.

> The name is an anagram: **OIL + GAS + LNG → SIGNAL LOG**.

## Status

Solution skeleton. Decisions are recorded in [docs/adr](docs/adr/README.md).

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

`src/SignalLog.Web` is a React project with TypeScript, built by Vite (ADR 0022). It needs Node.js 26 (`.nvmrc`); the page shows the samples of the PriceTick v1 contract until the Query API serves prices. The [TypeScript coding standard](docs/standards/typescript.md) says how the code is written and what checks each rule.

```powershell
Set-Location -LiteralPath src/SignalLog.Web
npm ci
npm run dev              # the page on http://localhost:5173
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
