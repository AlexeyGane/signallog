# 0022 — Web UI framework: React with TypeScript

| Field | Value |
|---|---|
| Status | Accepted 2026-12-12 |
| Date | 2026-12-12 |
| Deciders | Solution Architect, Key Developer *(both roles held by one person — see README)* |
| Supersedes | [0015](0015-ui-and-real-time-push.md) in part: the choice of the UI framework only |
| Related | [0000](0000-cost-optimization-strategy.md), [0005](0005-identity-and-access.md), [0009](0009-event-driven-ingestion.md), [0012](0012-message-contract-and-versioning.md), [0015](0015-ui-and-real-time-push.md) |
| Traces to | NFR-PERF-01 (tick-to-screen latency), C4 L2: Web UI; Azure Boards Feature "Real-time web UI" |

## Context and Problem Statement

[ADR 0015](0015-ui-and-real-time-push.md) chose Blazor WebAssembly on Azure Static Web Apps, with Azure SignalR Service in serverless mode fed by a function on the subscription `live-push`. Its first driver was C#/.NET end to end, and it rejected a React SPA because it adds a second language and toolchain to a .NET-focused portfolio. No UI code exists yet.

SignalLog is a portfolio project: it shows the author's skills to employers. That purpose was implicit when ADR 0015 was written. On 2026-12-04 the owner made it an explicit decision driver: the UI should use a framework that is in demand on the job market and that the author does not yet show. This changes the weight of the old driver "one language end to end", so the framework decision is taken again here.

Only the framework changes. Static Web Apps Free, Azure SignalR Service in serverless mode, the `live-push` broadcaster, groups per instrument and the Query API for the initial state stay as ADR 0015 decided. *Updated 2026-12-27: the broadcaster is postponed and the subscription removed ([0015](0015-ui-and-real-time-push.md), revision 1); the web UI polls the Query API.*

The question is: **which framework does the web UI use?**

## Decision Drivers

- D1 — Demand on the job market for the framework.
- D2 — Learning value: what the author learns and can show in an interview.
- D3 — Price charts: a mature charting library for financial time series with live updates.
- D4 — One language and a shared contract: the cost of a second language and toolchain, and how the UI gets the types of the PriceTick v1 contract ([0012](0012-message-contract-and-versioning.md)).

Two concerns of the board criteria are not drivers here, because all three options meet them in the same way (see *Weighted evaluation*): the integration with Azure SignalR Service in serverless mode, and hosting on Static Web Apps Free.

## Considered Options

1. React with TypeScript
2. Blazor WebAssembly (the choice of ADR 0015)
3. Angular

## Decision Outcome

**Chosen option:** React with TypeScript, because it is by far the most used of the three frameworks (D1), it is new to the author together with its language and toolchain (D2), and the financial charting library that fits SignalLog is called directly from its code (D3). Its cost is a second language and toolchain (D4); generating the contract types from `contracts/schemas` keeps a single source of the contract.

### Weighted evaluation

Method: [weighted evaluation](README.md#weighted-evaluation-method). *Expert judgement (one assessor), not a measurement.*

Weights (swing weighting, fixed before scoring; the owner named D1, D2 and D3 as the drivers that matter most):

| Criterion | Driver | Weight | Why this weight |
|---|---|---|---|
| Job market demand | D1 | 40 | The purpose of the project; the gap between the most and the least used option is the largest of all drivers |
| Learning value | D2 | 25 | The second reason for the change; the gap is real but smaller, because every option teaches something |
| Price charts | D3 | 20 | Charts are the main screen, but a chart can be wrapped in any framework at some cost |
| One language, shared contract | D4 | 15 | Still a cost, now outweighed by D1: the owner did not name it among the drivers that matter most |

Scale anchors:

| Criterion | 1 | 3 | 5 |
|---|---|---|---|
| Job market demand | Under 10 % of the respondents of the Stack Overflow survey used it in the past year | 10–30 % | Over 30 % |
| Learning value | Nothing new for the author | A new framework in a known language, or a newer version of a known framework | A new framework with a new language and toolchain, widely used |
| Price charts | Charts only through a JavaScript library and hand-written interop | A library with a wrapper for the framework | A financial charting library called directly from the code of the UI |
| One language, shared contract | A second language; the contract types written by hand | A second language; the contract types generated from the schema in CI | One language; the contract types shared as code |

| Criterion (weight) | React with TypeScript | Blazor WebAssembly | Angular |
|---|---|---|---|
| Job market demand (40) | 5 | 1 | 3 |
| Learning value (25) | 5 | 3 | 3 |
| Price charts (20) | 5 | 2 | 4 |
| One language, shared contract (15) | 3 | 5 | 3 |
| **Weighted score** | **4.70** | **2.30** | **3.20** |

Evidence behind the scores:

- **D1.** In the Stack Overflow Developer Survey 2026, 41.5 % of the 10,281 respondents to the question on web frameworks had done extensive work in React over the past year, 16.0 % in Angular and 6.7 % in Blazor[^so-survey-2026-technology].
- **D2.** The author works in C# daily and has worked with AngularJS and Angular 2; React and the TypeScript toolchain are new (author's assessment).
- **D3.** Lightweight Charts by TradingView is an open-source library for financial charts under the Apache 2.0 license with streaming updates[^tradingview-lightweight-charts]. A React or Angular component calls it directly from its own TypeScript code; Blazor reaches a JavaScript library only through JS interop, which calls JavaScript functions from .NET with JSON-serializable arguments[^ms-blazor-js-interop]. The score of Angular is 4, not 5, because its charting components are less common than React's (author's assessment).
- **D4.** Blazor shares `SignalLog.Contracts` as C# code. React and Angular use TypeScript types generated from `contracts/schemas/price-tick/v1.json` by `json-schema-to-typescript`[^json-schema-to-typescript]; a CI check fails when the generated file is out of date.

Drivers not scored, because all options meet them in the same way:

- **SignalR in serverless mode.** The client of every option calls the function `negotiate` and connects with the URL and token it returns; SignalR has client SDKs for .NET and JavaScript, and a browser client needs CORS on the function app[^ms-signalr-functions-config].
- **Static Web Apps Free.** Static Web Apps lists React, Angular and Blazor WebAssembly among its build presets[^ms-swa-front-end-frameworks], and its sign-in with Microsoft Entra ID[^ms-swa-overview] does not depend on the framework.

Sensitivity: React with TypeScript dominates Angular (it scores at least as well on every criterion), so no weights make Angular win. Blazor WebAssembly wins only on D4. With the scores above, Blazor wins when the weight of D4 exceeds about two thirds of the total, for example D1 = 10, D2 = 10, D3 = 10, D4 = 70. That is the weighting of ADR 0015, which this decision changes on purpose, so it is not a plausible weighting now.

The table leaves out effort, which is not a driver: React with TypeScript takes the most time to learn and adds a toolchain to CI. *Consequences* names that cost.

### Consequences

- Good, because the UI shows the framework used by the largest share of developers in the 2026 survey[^so-survey-2026-technology].
- Good, because the charts use a financial charting library directly, without interop code.
- Good, because the contract still has one source: the JSON Schema in `contracts/schemas`, which the ingress, the ingestion, the gateway and now the UI all use.
- Bad, because a second language and toolchain enter the repository: Node.js, npm, a TypeScript compiler and a linter, each with its own updates.
- Bad, because the C# coding standard does not cover the UI code: a TypeScript standard must be written before the code grows.
- Neutral, because Blazor's larger first download[^ms-blazor-hosting-models], one of the costs that ADR 0015 accepted, no longer applies.

Follow-up work, as stories of the Feature "Real-time web UI":

1. A TypeScript coding standard: a section of [`docs/standards/coding.md`](../standards/coding.md) or a standard of its own, with the linter rules that enforce it.
2. CI for the UI: install, type check, lint, test and build in `ci.yml`; Dependabot for the npm ecosystem, which it supports[^gh-dependabot-ecosystems]; CodeQL for JavaScript and TypeScript, which it analyzes[^codeql-supported-languages].
3. The contract types generated from `contracts/schemas` and the check that they are current.
4. The UI skeleton: the Static Web App, the SignalR Service, the `negotiate` and broadcast functions, and a page with the latest prices.

### Confirmation

- The UI project in the repository is React with TypeScript, and no Blazor project is added.
- The CI job of the UI runs on every pull request that changes it, and CodeQL scans JavaScript and TypeScript.
- The contract types of the UI come only from `contracts/schemas`; a pull request that changes the schema without regenerating them fails.
- Review trigger: if the purpose of the project stops being a portfolio, or a later survey shows a different order of D1, the decision is reviewed in a new ADR.

## Pros and Cons of the Options

### React with TypeScript
- Good, because it is the most used of the three[^so-survey-2026-technology] and new to the author.
- Good, because financial charting libraries are written for it.
- Bad, because it adds a second language and toolchain.

### Blazor WebAssembly
- Good, because the UI and the backend share C# code and the contract types.
- Good, because the team has one language, one toolchain and one coding standard.
- Bad, because it is used much less than React and Angular[^so-survey-2026-technology], and it shows little that the backend does not already show.
- Bad, because charts need a JavaScript library through interop[^ms-blazor-js-interop].

### Angular
- Good, because it is widely used and uses TypeScript.
- Good, because the author knows its older versions, so the start is fast.
- Bad, because it is used less than React[^so-survey-2026-technology] and is not a new skill for the author.

## More Information

- ADR 0015 keeps every other decision about the UI; its status says it is superseded in part by this ADR.
- The weights were fixed on 2026-12-12, before the options were scored.

[^so-survey-2026-technology]: [Stack Overflow, Developer Survey 2026: Technology](../references/index.md#so-survey-2026-technology), section Web frameworks and technologies.
[^tradingview-lightweight-charts]: [TradingView, Lightweight Charts](../references/index.md#tradingview-lightweight-charts).
[^ms-blazor-js-interop]: [Microsoft Learn, Call JavaScript functions from .NET methods in ASP.NET Core Blazor](../references/index.md#ms-blazor-js-interop), section Invoke JS functions.
[^json-schema-to-typescript]: [json-schema-to-typescript on GitHub](../references/index.md#json-schema-to-typescript), sections Usage and Features.
[^ms-signalr-functions-config]: [Microsoft Learn, Azure Functions development and configuration with Azure SignalR Service](../references/index.md#ms-signalr-functions-config), sections Client development and Enabling CORS.
[^ms-swa-front-end-frameworks]: [Microsoft Learn, Configure front-end frameworks and libraries with Azure Static Web Apps](../references/index.md#ms-swa-front-end-frameworks), section Configuration.
[^ms-swa-overview]: [Microsoft Learn, What is Azure Static Web Apps?](../references/index.md#ms-swa-overview), section Key features.
[^ms-blazor-hosting-models]: [Microsoft Learn, ASP.NET Core Blazor hosting models](../references/index.md#ms-blazor-hosting-models), section Blazor WebAssembly.
[^gh-dependabot-ecosystems]: [GitHub Docs, Dependabot supported ecosystems and repositories](../references/index.md#gh-dependabot-ecosystems).
[^codeql-supported-languages]: [CodeQL documentation, Supported languages and frameworks](../references/index.md#codeql-supported-languages), section Languages and compilers.
