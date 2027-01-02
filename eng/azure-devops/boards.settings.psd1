# Desired state of the SignalLog Azure Boards project (ADR 0003).
# Initialize-AzureBoards.ps1 applies this file; it is safe to run repeatedly.
@{
    Project      = @{
        Name        = 'SignalLog'
        Description = 'Cloud-native, event-driven commodity market data platform on Azure (.NET 10). Code: https://github.com/AlexeyGane/signallog'
        Process     = 'Agile'
        # Public projects are not available to new organizations (Azure DevOps Sprint 258/260 release notes).
        Visibility  = 'private'
    }

    # One area per C4 container plus cross-cutting areas. The single team owns the root with children.
    Areas        = @('Architecture', 'Platform', 'Adapters', 'Ingress', 'Ingestion', 'Api', 'Web')

    # Scrumban has no sprints. Monthly iterations are the replenishment and review cadence
    # and give Delivery Plans a calendar. Paths: SignalLog\<yyyy>\<yyyy-MM>.
    Cadence      = @{
        FirstMonth = '2026-11'
        Months     = 6
    }

    Team         = @{
        WorkingDays         = @('monday', 'tuesday', 'wednesday', 'thursday', 'friday')
        # Bugs flow through the board like stories: one branch per Story or Bug (branching standard).
        BugsBehavior        = 'asRequirements'
        BacklogVisibilities = @{
            'Microsoft.EpicCategory'        = $true
            'Microsoft.FeatureCategory'     = $true
            'Microsoft.RequirementCategory' = $true
        }
    }

    # Scrumban board for the requirement level. WIP limits are sized for one person.
    # Column descriptions are shown on the board as the column's Definition of Done.
    Board        = @{
        Name    = 'Stories'
        Columns = @(
            @{ Name = 'Backlog'; Type = 'incoming'; State = 'New'; Limit = 0; Split = $false
               Description = '' }
            @{ Name = 'Ready'; Type = 'inProgress'; State = 'New'; Limit = 3; Split = $false
               Description = 'Definition of Ready: acceptance criteria written; related ADR/NFR linked; small enough to finish within 2 working days.' }
            @{ Name = 'In Progress'; Type = 'inProgress'; State = 'Active'; Limit = 2; Split = $true
               Description = 'Work item Active, branch <type>/AB<id>-<description> from main. Done when the change is implemented, checked and the evidence comment is in the work item.' }
            @{ Name = 'Review'; Type = 'inProgress'; State = 'Resolved'; Limit = 2; Split = $false
               Description = 'Pull request open with AB#<id> in title and description; CI green; every review thread resolved. Done when squash-merged, deployed, the result is recorded in the work item and the owner closes it by hand.' }
            @{ Name = 'Done'; Type = 'outgoing'; State = 'Closed'; Limit = 0; Split = $false
               Description = '' }
        )
        # Class of service for incidents and urgent bugs; sits above the default lane.
        Lanes   = @('Expedite')
    }

    DeliveryPlan = @{
        Name     = 'SignalLog Roadmap'
        Category = 'Microsoft.FeatureCategory'
    }

    # Seed backlog. Items are matched by type and title; existing items are left untouched.
    WorkItems    = @(
        @{
            Type        = 'Epic'
            Title       = 'Platform Foundation'
            Area        = 'Platform'
            Tags        = 'foundation'
            Description = 'Repository, build guardrails, CI/CD, Azure environments and the first end-to-end slice. Everything later increments build on.'
            Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/adr/README.md')
            Children    = @(
                @{
                    Type        = 'Feature'
                    Title       = 'Walking skeleton'
                    Area        = 'Platform'
                    Description = 'Thinnest end-to-end slice: a replayed tick travels adapter → API Management → ingress function → Service Bus → ingestion → Cosmos DB (ADR 0009, ADR 0010).'
                    Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/adr/0006-compute-hosting.md')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Solution skeleton'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; ADR-0012; ADR-0017'
                            AcceptanceCriteria = 'Solution builds with warnings as errors; banned-API fitness function passes; EventIds tests pass; CI workflow runs build, test, format and PR-title lint.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Define the PriceTick v1 contract'
                            Area               = 'Platform'
                            Tags               = 'ADR-0012; ADR-0014; ADR-0017; NFR-MNT-02'
                            AcceptanceCriteria = 'contracts/schemas/price-tick/v1.json (JSON Schema 2020-12) describes the CloudEvents envelope and data of signallog.price.tick.v1 as in ADR 0012, with instrument ids as in ADR 0014 and UTC timestamps as in ADR 0017, and allows unknown fields; SignalLog.Contracts holds the envelope and data types, one set of serializer options (decimal as JSON number, enums upper-case, UTC with Z) and a producer helper that sets a UUIDv7 id, time, type, dataschema and traceparent; contract tests in CI show that produced events and the samples validate, that a consumer reads a sample with unknown fields, and that invalid messages are rejected by the schema and by the deserializer.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Complete the PriceTick v1 contract with the review follow-ups'
                            Area               = 'Platform'
                            Tags               = 'ADR-0012; ADR-0017'
                            AcceptanceCriteria = 'The timestamp error of ContractJson tells a JSON null, an empty string and a value without Z apart, and a contract test covers the three cases; contracts/README.md and the consumer test name the unknown fields of valid-unknown-fields.json (partitionkey, data.openInterest), and the test checks that they are present; Fun facts explain the term wire format used in the contract code, in English and Russian; the build and the contract tests pass locally and in CI.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Replay adapter publishes a CloudEvents price tick'
                            Area               = 'Adapters'
                            Tags               = 'ADR-0010; ADR-0011; ADR-0012; ADR-0013'
                            AcceptanceCriteria = 'IMarketDataSource is the single source abstraction (ADR 0011); the replay source gives one synthetic last price per configured instrument, marked REPLAY, as a pure function of seed, instrument and time (reproducible across instances and runs, within a band around the base price, on the tick grid, small steps from minute to minute), with defaults near the market of November 2026; the timer-triggered function ReplayAdapter (no hyphen, ADR 0013) wraps each tick in signallog.price.tick.v1 with PriceTickEvents.Create, so every event has a UUIDv7 id, source /adapters/replay and the traceparent of the run, joined to the trace of the invocation; HttpTickPublisher posts each event in CloudEvents structured mode to the ingress endpoint /v1/ticks from the app setting Ingress__Endpoint (ADR 0010); tests in CI show that the produced events validate against the v1 schema, that the prices are reproducible and bounded, that all events of a run share its trace and have unique ids, and how the publisher posts and fails; the Walking skeleton description follows the ingestion path of ADR 0010.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Explain how the replay source generates prices'
                            Area               = 'Adapters'
                            Tags               = 'ADR-0011; ADR-0012'
                            AcceptanceCriteria = 'docs/domain/replay-price-generator.md explains why the replay price is a pure function of seed, instrument and time, how SplitMix64 and FNV-1a give reproducible random values at the knots and why System.Random and string.GetHashCode are not used, how cosine interpolation and the two noise layers shape the line, how the band and the tick grid are applied in decimal, and how large one minute''s step can be; charts and figures come from running ReplaySource; each property is mapped to its test; limits and next steps are listed; sources are cited with the date checked; the page is in the domain README and the site navigation, and the strict site build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Run the platform locally on emulators'
                            Area               = 'Platform'
                            Tags               = 'ADR-0016; ADR-0009'
                            AcceptanceCriteria = 'eng/local/Start-LocalPlatform.ps1 starts the Service Bus emulator and its SQL Server in Docker with docker-compose.yml, and the Cosmos DB emulator and Azurite on Windows when they are not running, then waits until each answers; the Service Bus emulator config declares the topic price-ticks with duplicate detection and the subscriptions persist and live-push (ADR 0009), within the limits of the emulator (message time to live 1 hour, duplicate detection window 5 minutes); the emulator ports listen on 127.0.0.1 only and the SQL port is not published, so a local SQL Server on 1433 keeps working; running the script accepts the licence terms of the emulator and SQL Server without a prompt, prints their links and on the first run writes eng/local/.env with a generated SQL password, which git ignores; -Stop removes the containers; eng/local/README.md lists the prerequisites, ports, connection settings and reset behaviour; Pester tests check the config, the compose file and the script, and the platform comes up on the owner''s machine.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Ingress forwards a price tick to Service Bus'
                            Area               = 'Ingestion'
                            Tags               = 'ADR-0010; ADR-0009; ADR-0012'
                            AcceptanceCriteria = 'The HTTP-triggered function IngestTick in func-signallog-ingress accepts POST /v1/ticks (no api prefix, the route API Management uses, ADR 0010); a body with a media type other than application/cloudevents+json gets HTTP 415; a body that does not match contracts/schemas/price-tick/v1.json, the schema the gateway''s validate-content uses, or whose type is not signallog.price.tick.v1, gets HTTP 400 with the validation errors, and nothing is sent; a valid tick is sent unchanged, byte for byte, to the Service Bus topic price-ticks with MessageId = id, ContentType application/cloudevents+json, Subject = type and the traceparent as an application property, and gets HTTP 202 Accepted (ADR 0009, ADR 0012); the function sends through ServiceBusClient registered with Microsoft.Extensions.Azure, because the isolated-worker output binding cannot set MessageId; the logic lives in SignalLog.Ingress.Core; unit tests in tests/SignalLog.Ingress.Tests touch no infrastructure (Service Bus is replaced by a fake) and run in CI; integration tests in tests/SignalLog.Ingress.IntegrationTests run against the Service Bus emulator, show that a sent tick reaches the subscriptions persist and live-push and that a duplicate within the detection window is dropped, and are skipped when no emulator connection is configured; local.settings.example.json files for the ingress and the adapter hold the emulator settings, and eng/local/README.md explains how to run the adapter and the ingress together; ADR 0010 says that the ingress checks the contract with the same schema as the gateway and has no business logic or database access; the adapter, the ingress and the emulator work together on the owner''s machine.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Ingestion persists a price tick idempotently'
                            Area               = 'Ingestion'
                            Tags               = 'ADR-0008; ADR-0009'
                            AcceptanceCriteria = 'The Service Bus-triggered function PersistTick in func-signallog-ingestion reads the subscription persist of the topic price-ticks and settles each message itself; it checks the body against contracts/schemas/price-tick/v1.json with the same code as the ingress, now in SignalLog.Contracts.Validation, and sends a message that does not match to the dead-letter queue at once with the schema errors as the reason; a valid tick is created in the container price-ticks with id = event id and pk = {instrumentId}|{yyyy-MM} of eventTimeUtc, and an HTTP 409 (the tick is already stored) counts as success, so a redelivered message creates no duplicate; then the document of the instrument in latest-prices keeps one price per price type and is replaced only by a newer tick, one with a larger order key (the UTC time with seven fractional digits, then the event id, so that the keys compare as ordinal strings; stored with each latest price), with optimistic concurrency on the ETag, so racing deliveries leave the newest price; the schema check asks only for the verdict and builds the list of errors only for a refusal: at most 20 errors and a count of the rest, without the summary lines of the keyword properties, and a test fails if the schema gains another applicator; a body that repeats a property name is refused by the check and by ContractJson, which also matches names exactly (ADR 0012 revision 1); concurrent checks answer as a single check does (unit test); the dead-letter description is cut at 4,096 characters; writes do not ask for the document back (EnableContentResponseOnWrite = false); any other failure leaves the message for redelivery (ADR 0008, ADR 0009); in Azure the function signs in to Cosmos DB with its managed identity, locally with the emulator key; the apps never create databases or containers: eng/local/Start-LocalPlatform.ps1 creates them in the emulator from eng/local/cosmos-config.json, each container with an indexing policy that indexes only the paths its queries filter on; the logic lives in SignalLog.Ingestion.Core; unit tests in tests/SignalLog.Ingestion.Tests touch no infrastructure and run in CI; integration tests in tests/SignalLog.Ingestion.IntegrationTests run against the Cosmos DB emulator in a database of their own and are skipped when no connection is configured; ADR 0008 revision 1 records the latest-prices model, the order key, the dead-letter rule, the indexing and the scale path that the story ''Ingestion handles a high tick rate'' implements; eng/local/README.md explains how to run the ingestion; the adapter, the ingress and the ingestion work together on the owner''s machine and the ticks appear in both containers.'
                        }
                    )
                }
                @{
                    Type        = 'Feature'
                    Title       = 'Azure environment baseline'
                    Area        = 'Platform'
                    Description = 'Subscription guardrails and identities so that GitHub Actions can deploy without secrets.'
                    Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/adr/0016-environments-and-infrastructure-as-code.md')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Resource groups, budgets and tags for dev and prod'
                            Area               = 'Platform'
                            Tags               = 'ADR-0000; ADR-0016'
                            AcceptanceCriteria = 'infra/subscription/main.bicep, deployed by the subscription owner with eng/azure/Deploy-AzureSubscription.ps1 as the deployment stack stack-signallog-subscription (detachAll, no deny settings), creates one resource group per environment of main.bicepparam, named rg-signallog-<env>, in Sweden Central, with the tags app, env and repo; prod now, dev later by one more entry in the list (ADR 0016 revision 1); the budget budget-signallog-monthly on the subscription, created by hand earlier and taken over by the stack under its name, is USD 20 per month with alerts at 50, 80 and 100 % of actual cost and at 100 % of forecast cost (ADR 0000); the alerts go to the signed-in owner or to -BudgetEmail, an address passed in SIGNALLOG_BUDGET_EMAIL and not kept in the repository; resource providers are registered by the deployments, not ahead; -WhatIf shows the changes without making them; the script is safe to run again; Pester tests replace the Azure CLI with a mock; CI compiles every Bicep and parameters file with a pinned Bicep version and fails on the linter rules that infra/bicepconfig.json raises to errors; after the merge the owner runs the script and rg-signallog-prod and budget-signallog-monthly exist; a later run keeps the first day of the budget (SIGNALLOG_BUDGET_START).'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'OIDC workload identity for GitHub Actions'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; ADR-0005'
                            AcceptanceCriteria = 'infra/subscription/main.bicep deploys, for each environment, the user-assigned managed identity id-signallog-github-<env> in rg-signallog-cicd with one federated credential for the jobs of the GitHub Environment <env> (issuer token.actions.githubusercontent.com, audience api://AzureADTokenExchange, the immutable subject with the owner and repository IDs) and makes it Contributor on rg-signallog-<env> only; no client secret exists; the GitHub Environment prod admits only main and is managed in eng/github/repository.settings.psd1; Deploy-AzureSubscription.ps1 writes AZURE_CLIENT_ID, AZURE_TENANT_ID and AZURE_SUBSCRIPTION_ID to the GitHub Environment as secrets; the workflow iac.yml, run by hand on main, signs in with azure/login pinned to a commit, runs az account show and fails unless the identity sees exactly rg-signallog-prod; ADR 0016 revision 2 records the design; Pester tests replace the Azure CLI and the GitHub CLI with mocks.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Deploy the platform resources of an environment with Bicep'
                            Area               = 'Platform'
                            Tags               = 'ADR-0005; ADR-0006; ADR-0007; ADR-0008; ADR-0009; ADR-0016'
                            AcceptanceCriteria = 'infra/environment/main.bicep with prod.bicepparam deploys into rg-signallog-<env>: Log Analytics with a daily cap and a workspace-based Application Insights component, the storage account of the function apps, Service Bus Standard with the topic price-ticks (duplicate detection, 10 minutes) and the subscriptions persist and live-push, and Cosmos DB on the free tier with a total throughput limit of 1000 RU/s, the database signallog and the containers of the local emulator; shared keys are off on storage, Service Bus and Cosmos DB; a pull request that changes the template gets the what-if of prod as a comment, run in the GitHub Environment prod-plan by id-signallog-github-prod-plan as a what-if of the deployment stack, with the custom role SignalLog stack what-if reader on rg-signallog-prod (read, and write what-if results only); main deploys prod as the deployment stack stack-signallog-prod (detachAll) after the owner approves the run on the GitHub Environment prod; ADR 0016 revision 3 records the design; Pester tests check the template, the workflow and the GitHub settings. The function apps and their data roles move to the story that deploys the apps.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Deploy the function apps from CI'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; ADR-0006'
                            AcceptanceCriteria = 'The environment template adds the function apps of the ingress, the ingestion and the adapters on Flex Consumption with .NET 10, each with a system-assigned identity and only the roles it needs: its own deployment and host storage, Application Insights, and the data roles of ADR 0005; the identity of GitHub Actions may assign only those roles to service principals (Role Based Access Control Administrator with a condition), recorded in a revision of ADR 0005; until API Management (AB#67) the ingress accepts only Microsoft Entra tokens for the app registration SignalLog Ingress (App Service authentication), and the replay adapter is deployed with its function disabled; main publishes the three apps with the identity of GitHub Actions after the owner approves the run; a tick sent to the ingress in Azure with the owner''s token is stored in Cosmos DB with the same trace id in Application Insights.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Show the what-if of main next to the approval of a deployment'
                            Area               = 'Platform'
                            Tags               = 'ADR-0016'
                            AcceptanceCriteria = 'On a push to main and on a manual run, iac.yml runs what-if (prod) in the GitHub Environment prod-plan for the commit of the run and writes the result to the summary of the job; deploy (prod) needs that job, so the run asks for the approval only after the what-if and the summary sits on the same page; a pull request still gets the what-if as a comment; a failed what-if stops the run before the approval; Pester tests of the workflow cover the triggers and the order of the jobs.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Protect the ingestion path with API Management'
                            Area               = 'Platform'
                            Tags               = 'ADR-0005; ADR-0010'
                            AcceptanceCriteria = 'API Management on the Consumption tier validates the token of the producer (app role Prices.Publish of the app registration SignalLog Ingestion API) and the body against the schema, and calls the ingress with its managed identity; the ingress accepts only that token. The replay adapter signs in with its managed identity, so the adapter, the gateway, the ingress, Service Bus and Cosmos DB work end to end in prod. An owner script creates the app registration and assigns the app roles: Prices.Publish to the adapter and to the owner, access to the ingress to the gateway; it is safe to run again. Send-TestTick.ps1 sends a tick through the gateway with the token of the owner and is refused without it. The replay adapter stays disabled in the template; an owner script turns it on for a test window and off again. The adapter also sends the traceparent of the tick as an HTTP header, so the requests of the gateway and the ingress join the trace of the tick. In Azure the ingestion logs System.Net.Http.HttpClient at Warning, so completing messages does not fill the daily cap of Log Analytics. Unit and Pester tests cover the new code and templates.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Give the owner read access to the production data'
                            Area               = 'Platform'
                            Tags               = 'ADR-0005; ADR-0010; ADR-0016'
                            AcceptanceCriteria = 'The owner reads the data of prod with his own Entra ID account and nothing is assigned by hand. infra/environment/main.bicep takes a list of the object IDs of people who read the data (prod.bicepparam holds the owner''s); for each, the stack assigns the Cosmos DB Built-in Data Reader role (a Cosmos DB SQL role assignment on the account) and Azure Service Bus Data Receiver on the namespace, so Data Explorer and Service Bus Explorer in the portal work with Microsoft Entra authentication while key authentication stays disabled. The delegation condition of the pipeline identity in infra/subscription/main.bicep allows the principal type User for Azure Service Bus Data Receiver only, so the pipeline still cannot give any other role to a person; ADR 0005 records the change. The two assignments made by hand on 2026-12-12 are removed before the first deployment of the template, after the owner confirms. A request file for the ingestion gateway (POST /v1/ticks with a valid PriceTick v1) runs both in Visual Studio and in REST Client for VS Code; the Entra ID token is not stored in the file, and infra/README.md explains how to get it with az account get-access-token. The adapter function app logs the category System.Net.Http.HttpClient at Warning, like the ingestion. Pester tests cover the parameter, the role assignments and the condition; a portal check after the deployment shows that both explorers work and that the role assignments made by hand are gone.'
                        }
                    )
                }
                @{
                    Type        = 'Feature'
                    Title       = 'Real-time web UI'
                    Area        = 'Web'
                    Tags        = 'ADR-0015'
                    Description = 'The screen of SignalLog: current prices with their source badge and age, price charts, and live updates pushed through Azure SignalR Service in serverless mode by a function on the subscription live-push (ADR 0015, ADR 0009). Hosted on Azure Static Web Apps Free; initial state from latest-prices through the Query API; Entra ID sign-in with Viewer and Admin roles (ADR 0005). The UI framework is decided first by its own ADR.'
                    Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/adr/0022-web-ui-framework.md')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Decide the web UI framework'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0015; ADR-0022'
                            AcceptanceCriteria = 'ADR 0022 ''Web UI framework'' decides the framework of the web UI and supersedes ADR 0015 in that part only: Azure Static Web Apps Free, Azure SignalR Service in serverless mode, the live-push broadcaster and the Query API for the initial state stay as ADR 0015 decided. ADR 0015 chose Blazor WebAssembly for C#/.NET end to end and rejected React for adding a second language and toolchain; ADR 0022 states which decision driver changed and why. Considered options: React with TypeScript, Blazor WebAssembly, Angular. Decision drivers, each with cited evidence (sources.toml, footnotes): demand on the job market for the framework; integration with Azure SignalR Service in serverless mode (negotiate function, client library, groups per instrument); sharing the contract with the backend (for TypeScript: types generated from contracts/schemas, the single source of the PriceTick v1 contract, ADR 0012); learning value for the author; cost on Static Web Apps Free and in CI (Node toolchain, linting, Dependabot and CodeQL for the new ecosystem); charting libraries for price charts. Consequences name the follow-up work: a TypeScript coding standard or a section of docs/standards/coding.md, the CI job and supply chain settings for npm, and the stories of this feature. ADR 0015 gets the status ''Superseded in part by 0022'' with the date; the C4 container diagram and docs/adr/README.md list the new ADR.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Show prices on a first React page'
                            Area               = 'Web'
                            Tags               = 'ADR-0015; ADR-0022'
                            AcceptanceCriteria = 'The first slice of the web UI decided in ADR 0022, without Azure resources yet. src/SignalLog.Web is a React project with TypeScript built by Vite, and the Blazor placeholder it replaces is gone from the repository and from SignalLog.slnx. The TypeScript types of PriceTick v1 are generated from contracts/schemas/price-tick/v1.json with json-schema-to-typescript, and a check fails when the generated file is not current. The page lists prices from a fixture made of the samples in contracts/samples/price-tick/v1, each with its source badge (LIVE or REPLAY) and its age, as ADR 0015 asks. npm scripts type check, lint (ESLint with the typescript-eslint recommended rules) and test (Vitest) the project, and a job of ci.yml runs them with a pinned Node.js version on every pull request that changes the UI or the schema. README and the documentation say how to run the page locally. The TypeScript coding standard, Dependabot for npm and CodeQL for JavaScript and TypeScript follow in their own stories.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Write down the TypeScript coding standard'
                            Area               = 'Web'
                            Tags               = 'ADR-0022'
                            AcceptanceCriteria = 'docs/standards/typescript.md records how TypeScript is written in src/SignalLog.Web and, for every rule, what enforces it: the type check (tsc), the linter (ESLint), the formatter (Prettier) or the review, in the form of the C# coding standard, with sources cited by key. The TypeScript configuration is split by where the code runs: tsconfig.app.json for the page (browser, vite/client types), tsconfig.node.json for the tool configuration and the scripts (Node types), and tsconfig.json only references the two; the type check also covers scripts/generate-contracts.mjs. The compiler options include noPropertyAccessFromIndexSignature, so a misspelt property of an open contract type ([k: string]: unknown) fails the type check. ESLint uses the strictTypeChecked and stylisticTypeChecked configurations of typescript-eslint with type information; a default export in src fails the lint (named exports only). Prettier formats every file of the project with a line width of 120, and the job web of ci.yml fails when a file would change. The standard records when to move to TypeScript 7: after 7.1, once typescript-eslint supports it. The existing code passes all checks; README says how to run them.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Update and scan the web UI dependencies in CI'
                            Area               = 'Web'
                            Tags               = 'ADR-0004; ADR-0022'
                            AcceptanceCriteria = 'Dependabot updates the npm dependencies of src/SignalLog.Web weekly, with grouped pull requests for packages that must move together, and does not offer TypeScript 7 while typescript-eslint does not support it (TypeScript coding standard, section 8). CodeQL analyses JavaScript and TypeScript next to C# and the workflows, with the same query suite. The job web of ci.yml fails on a known high or critical vulnerability of an npm dependency (npm audit), and NFR-SEC-03 names npm next to NuGet and GitHub Actions. The ruleset of main requires the check web, set from eng/github/repository.settings.psd1 and covered by its Pester tests; the change workflow and the TypeScript coding standard name the new required check. The current dependencies have no high or critical vulnerability.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Host the web UI on Azure Static Web Apps'
                            Area               = 'Web'
                            Tags               = 'ADR-0000; ADR-0015; ADR-0016; ADR-0022'
                            AcceptanceCriteria = 'infra/environment deploys a Static Web App stapp-signallog-<env>-<suffix> on the Free plan through iac.yml, in its own module static-web-app.bicep with the tags of the environment. Its region is East US 2, an exception to Sweden Central that ADR 0016 records: Static Web Apps offers few regions, the region places only managed functions, the static content is served globally, and West Europe did not accept new customers when the app was created. The app is not linked to a repository and has no staging environments for pull requests: the next story deploys main to it from web.yml with the deployment token, which the template neither reads nor outputs. The stack outputs the name and the default host name of the app for web.yml. The site is public until a later story adds the Microsoft Entra ID sign-in with the roles Viewer and Admin (ADR 0015). ADR 0016 records the resource, its plan, its region and why the site is public for now, with sources cited by key (plans and quotas of Static Web Apps, the Bicep reference of Microsoft.Web/staticSites); infra/README.md lists the app. The what-if of the pull request adds only the Static Web App, and after the deployment its default host name answers over HTTPS. The cost line of ADR 0000 stays at 0.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Deploy the web UI from CI'
                            Area               = 'Web'
                            Tags               = 'ADR-0004; ADR-0005; ADR-0016; ADR-0023'
                            AcceptanceCriteria = 'A push to main that changes src/SignalLog.Web or contracts/schemas runs .github/workflows/web.yml, and so can a manual run; a change to web.yml alone does not deploy. The job runs in the GitHub Environment prod-web, which admits only main and asks no one, managed in eng/github/repository.settings.psd1. It signs in with OpenID Connect as id-signallog-github-prod-web, which the subscription baseline deploys in rg-signallog-cicd with a custom role on rg-signallog-prod that may only read the resource group, the deployment stack and the Static Web App and list its secrets; Deploy-AzureSubscription.ps1 writes the identifiers to prod-web. The job reads the name of the app from the output webApp of the stack, reads the deployment token when it runs and masks it, builds the web UI with npm ci and the build script, and uploads dist with Azure/static-web-apps-deploy pinned to a commit SHA, with the app build skipped, to the production environment of the app. The token is stored nowhere in GitHub. The build carries its version: web.yml passes the commit SHA as VITE_BUILD_COMMIT, the build writes version.json with the commit and the build time to the root of the site, index.html carries it in a meta tag named build, and the footer of the page shows the short SHA with a link to the commit; a local build shows dev. A Vitest test covers the footer. After the upload the job reads version.json from the default host name, bypassing caches, and fails unless its commit is the commit that it built, after a few retries. One deployment runs at a time. ADR 0023 records the workflow, the identity, why the token is read at run time and the version of a build; infra/README.md tells how to deploy again and roll back. Pester covers the role, the environment and the workflow; actionlint and PyYAML pass on web.yml. After the merge the site shows the page of prices instead of the default page of Static Web Apps.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Show the latest prices and a bar chart from the Query API'
                            Area               = 'Web'
                            Tags               = 'ADR-0015; ADR-0022; ADR-0024'
                            AcceptanceCriteria = 'The web UI reads the public Query API through API Management instead of the contract samples. When the page opens, it loads the latest prices and shows, for each product, the instrument with the newest price, so contracts that stopped trading drop out; each row keeps its source badge and age. A click on a row loads the OHLC bars of that instrument and draws them as candlesticks with Lightweight Charts. The interval (1m, 5m or 15m) is chosen on the page, the number of bars is the default of the API, and a caption names the interval, the number of bars and their time span in UTC. A Refresh button loads the prices and the open chart again; the page does not poll. A failed request or an empty answer shows a message instead of an empty table or chart. The base URL of the API comes from VITE_QUERY_URL: web.yml reads it from the output queryUrl of the stack, and a production build fails without it. npm run dev uses the gateway of prod, whose CORS policy allows the local Vite server. The table, the source badge and the chart share one source kind type. src/SignalLog.Web is a JavaScript project (.esproj) in SignalLog.slnx, so Visual Studio starts it together with the function apps; dotnet build in CI does not run npm. Vitest tests cover the choice of rows, the conversion of bars for the chart, the caption, the API client with a fake fetch and the page with a fake API; the job web of ci.yml passes. README explains how to run the page against prod. After web.yml deploys, the site shows the prices from the Query API and a chart for the selected instrument.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Update the prices and the chart without a Refresh button'
                            Area               = 'Web'
                            Tags               = 'ADR-0022; ADR-0024'
                            AcceptanceCriteria = 'While the live demo runs and the tab is visible, the table of latest prices and the open chart update by themselves; the page has no Refresh button. One timer, set in one place (pricePollMilliseconds, 5 seconds), reads GET query/v1/prices/latest; a read that is still under way is not replaced by the next one.<br><br>Chart: every answer moves the newest bar to the latest price with series.update(), and the high and the low of the prices seen since the last read of the bars stay. The first price of a new bar starts that bar at once, and the page then reads the bars once, which corrects the bar that has closed. The zoom and the scroll that the reader chose stay; setData is used only for the first bars of a chart and when bars may be missing. The bar length stays 1 minute and the first read 120 bars; new bars are added to them.<br><br>Demo off: the page reads the prices when it opens and once more 10 seconds after a demo that it showed has stopped, and otherwise doesn''t call the Query API; the notice of frozen prices stays. A hidden tab reads nothing, and a tab that becomes visible while the demo runs reads at once.<br><br>A failed read shows its message and keeps the table and the chart. While the demo runs, the next poll makes the read again; otherwise a button "Try again" next to the message does.<br><br>Vitest covers the timer, the merge of bars, the updates of the chart, the last read, the hidden tab and the failed reads; the job web of ci.yml passes. README.md and ADR 0024 (revision 2) describe the behavior. After web.yml deploys, the page of prod updates during a live demo without a click and keeps the zoom when a new bar starts.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'The live demo page must not treat a visible tab as hidden'
                            Area               = 'Web'
                            Tags               = 'ADR-0022; ADR-0024'
                            AcceptanceCriteria = 'While the page is visible, it counts as visible even if the browser sent no visibilitychange event: within about a second, at the next tick of the clock of the page, a running live demo reads the latest prices again and sends its heartbeats. A page that was hidden without the event stops both in the same way. With the event the page reacts at once, as before.<br><br>useLiveDemo reads document.visibilityState with useSyncExternalStore, so there is no copy of it in the state of the page that can go stale. The idle time, the intervals and the quotas of ADR 0024 do not change.<br><br>Vitest covers a change of the visibility without the event in both directions; both tests fail on the code before the change. The job web of ci.yml passes. After web.yml deploys, a page of prod that opened hidden and was then shown updates its prices during a live demo without a reload.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Compare several instruments on one chart (percent lines) and the Query API reads it needs'
                            Area               = 'Web'
                            Tags               = 'ADR-0012; ADR-0022; ADR-0024'
                            AcceptanceCriteria = 'Query API: GET query/v1/bars returns the OHLC bars of 1 to 4 instruments in one answer, in the order of the request. Parameters: instrumentIds (comma-separated, required), interval and limit as in the bars of one instrument, and since, an optional time in UTC: the answer then holds only the bar that contains this time and newer bars, each of them whole. For each instrument the answer says whether it is complete, that is, whether no older bar was left out because of the limit or of the most ticks that a request may read. Query__MaxTicksPerRequest bounds the whole request and is shared equally by its instruments, so a request for four instruments never reads more ticks than a request for one may read today. With since, the ticks before that bar are not read from Cosmos DB.<br><br>The two existing operations keep their routes, parameters and answers. contracts/openapi/query-v1.json describes the new operation, API Management imports it from there and refuses wrong parameters with HTTP 400 before the function is called; the answer has a JSON Schema, a sample, C# types and TypeScript types (npm run contracts). Tests cover the parameters, the shared limit, since across months, the contract and the document.<br><br>Web UI: a checkbox in each row of the price table adds the instrument to the chart, up to four. One instrument is drawn as candlesticks, as before; two or more are drawn as lines in percent of change since the left edge of the chart, with a legend that names each line and its change. The lines update with the shared timer of the page (pricePollMilliseconds) while the live demo runs and the tab is visible: every answer with the latest prices moves the end of each line, and the bars are read again only when a new bar starts, in one request with since. The zoom and the scroll that the reader chose stay.<br><br>The story only reads data: no new resource, role, app setting or timer, and no higher rate of ticks. A comparison makes at most one request for bars per new bar, as the chart of one instrument does.<br><br>Delivery in two pull requests (change-workflow.md, "Infrastructure first"): first the API, the OpenAPI document and the gateway, then the web UI. After the first, the new operation answers through the gateway of prod and the site works as before; after the second, the site compares TTF and Brent during a live demo without a click and keeps the zoom when a new bar starts.'
                        }
                    )
                }
                @{
                    Type        = 'Feature'
                    Title       = 'Documentation site'
                    Area        = 'Architecture'
                    Description = 'Public documentation site built from docs/ with Zensical and published to GitHub Pages; broken links and anchors fail the build.'
                    Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/adr/0020-documentation-site.md')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Decide the documentation site generator'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0001; ADR-0020; NFR-DOC-01'
                            AcceptanceCriteria = 'ADR 0020 records the generator choice with a weighted evaluation; ADR 0001 is marked superseded; the documentation standard exists and is linked from ADR 0001.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Publish the documentation site to GitHub Pages'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; ADR-0020; NFR-DOC-01'
                            AcceptanceCriteria = 'zensical.toml with explicit navigation and a landing page; strict build passes locally and in CI; docs workflow builds on pull requests and deploys on main with SHA-pinned actions and hash-pinned Python packages; the site is reachable at https://alexeygane.github.io/signallog/.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Publish the cover note as an unlisted page'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0020; NFR-DOC-01'
                            AcceptanceCriteria = 'The cover note is published at https://alexeygane.github.io/signallog/note/; it is not in the navigation, search or sitemap.xml and carries noindex; its links point to site pages and pass the strict build; the documentation standard describes unlisted pages.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Publish Fun Facts in English and Russian'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0020; NFR-DOC-01'
                            AcceptanceCriteria = 'Fun facts are published in English and Russian, both in the navigation and linked to each other; every fact cites a source; the documentation standard describes Russian mirrors.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Mirror the cover note in English'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0020; NFR-DOC-01'
                            AcceptanceCriteria = 'The cover note is generalised beyond one reader and published in English as an unlisted mirror of the Russian page, under the rules for unlisted pages and mirrors in the documentation standard.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Update the cover note'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0020; NFR-DOC-01'
                            AcceptanceCriteria = 'The cover note at /note/ reflects the current state of the project and is ready to be sent to its reader (21 ADRs including 0020; CodeQL shown as planned, not as done; the change workflow standard referenced); it has a clickable table of contents with stable anchors (attr_list enabled in zensical.toml, no other page changes); every link resolves and the strict site build passes; it stays unlisted (not in nav, search or sitemap.xml, noindex); Fun facts gain two stories in English and Russian with primary sources: the fitness function and the tj-actions/changed-files tag incident; the repository file is the source of the note and the Claude document copy points to the site as the current version.'
                        }
                    )
                }
                @{
                    Type        = 'Feature'
                    Title       = 'Citations and references'
                    Area        = 'Architecture'
                    Tags        = 'ADR-0021; NFR-DOC-01'
                    Description = 'Every external fact in the documentation and the code cites one entry of a single bibliography by a stable key; terms and concepts link to their registers; links from code resolve on the site; CI keeps it so.'
                    Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/adr/0021-citation-and-reference-model.md')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Record the citation and reference model in ADR 0021'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0021; ADR-0020; NFR-DOC-01'
                            AcceptanceCriteria = 'docs/adr/0021-citation-and-reference-model.md is Accepted and records options A-D (source lists per page, full footnotes per page, Pandoc keys with a plugin, shortened footnotes with one bibliography), the drivers and the consequences; docs/standards/references.md describes keys, entry fields, footnotes, roles of sources, the date checked and the date of a fact, links from code and explicit anchors, and says that converting citations in an Accepted ADR is an editorial change; the documentation standard, the ADR conventions, the domain conventions, the concepts page and the ADR template point to it; the Feature and its stories are in boards.settings.psd1; the strict build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Publish the bibliography from sources.toml'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0021; NFR-DOC-01'
                            AcceptanceCriteria = 'zensical.toml enables footnotes, abbr, pymdownx.snippets with auto_append of includes/abbreviations.md and the feature content.footnote.tooltips; docs/references/sources.toml holds entries with CSL field names, tier and stability; eng/docs/build_references.py validates the entries and writes docs/references/index.md with one anchor per key, entries grouped by kind and a Cited in list, and --check fails when the entries are invalid or the page is out of date; unittest tests cover the generator, and the docs workflow runs them and --check before the build; docs/domain/replay-price-generator.md, ADR 0021 and the documentation standard cite their sources by footnotes, and the replay page has explicit anchors knots, splitmix64, uniform, instrument-key and two-layers; eng/docs/references-legacy.txt lists the pages that are not migrated yet; the strict build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Check citations and links from code in CI'
                            Area               = 'Platform'
                            Tags               = 'ADR-0021; ADR-0004; NFR-DOC-01'
                            AcceptanceCriteria = 'eng/docs/check_references.py reports unused footnotes, external URLs outside the bibliography, bibliography entries that are cited nowhere and not marked further_reading, unused concepts, different keys in an English page and its Russian mirror, links from code and configuration to site pages or anchors that do not exist, and ADR, NFR or BR ids and source keys in code that do not exist; pages listed in eng/docs/references-legacy.txt get warnings, all others errors; the docs workflow runs build_references.py --check and the checker after the build and also runs on changes under src/, tests/, contracts/ and eng/azure-devops/; links, identifiers and source keys in code are errors from the start, because code has no legacy list; the pull request template asks whether external sources are cited by key; unittest tests cover each kind of finding; the workflow tests pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Cite sources by key on the domain pages'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0021; ADR-0011; ADR-0014; ADR-0017'
                            AcceptanceCriteria = 'market-data-sources, market-conventions, tenors-and-delivery-periods, time-and-delivery and model cite every external fact by a footnote to the bibliography; no external URL and no checked date remains on these pages, and the date of a fact stays in the text; every source is read again and its accessed date set, and a statement that its source does not support is corrected, marked unverified or removed; dates in the text are ISO 8601, except where a column spells out how an identifier reads; concepts are linked at first use and each page links the glossary (links to single terms follow when terms get anchors); the pages are removed from the legacy list; the bibliography accepts the CSL type legislation; the checker counts a footnote followed by a colon as used; the strict build and check_references.py report no errors.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Give every glossary term an anchor and a tooltip'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0021; NFR-DOC-01'
                            AcceptanceCriteria = 'Every term in docs/domain/glossary.md has an explicit anchor; the sources of the glossary are footnotes to the bibliography; includes/abbreviations.md lists the abbreviations of the glossary and is appended to every page; links to glossary sections elsewhere point to terms; the page is removed from the legacy list.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Cite sources by key in ADRs 0000 to 0010'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0021'
                            AcceptanceCriteria = 'External links in the text and in More Information of ADRs 0000 to 0010 are footnotes to the bibliography; More Information keeps only links to other decisions; no decision text changes; concepts are linked at first use; the files are removed from the legacy list.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Cite sources by key in ADRs 0011 to 0020 and the ADR log'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0021'
                            AcceptanceCriteria = 'External links in ADRs 0011 to 0020 and in docs/adr/README.md are footnotes to the bibliography; More Information keeps only links to other decisions; no decision text changes; concepts are linked at first use; the files are removed from the legacy list.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Cite sources by key in the requirements and standards'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0021; NFR-DOC-01'
                            AcceptanceCriteria = 'The requirements README, the NFR catalogue, the business rules, the branching and release standard, the change workflow standard and the C# coding standard cite external sources by footnotes to the bibliography; no external URL and no checked date remains on these pages, and the date of a fact stays in the text; every source is read again and its accessed date set, and a statement that its source does not support is cited to a primary source, or removed where none is found; their Sources lists become footnotes or Further reading; terms are linked to the glossary at first use; the example in section 8 of the coding standard links to the explicit anchor #two-layers instead of #6-two-layers; the pages are removed from the legacy list; the strict build and check_references.py report no errors.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Generate the concepts register with sources by role'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0021; NFR-DOC-01'
                            AcceptanceCriteria = 'Concepts are kept in docs/standards/concepts.toml with sources by role (origin, definition, evidence, method or data, further reading, disputes) and links to stories, decisions and code; the concepts page is generated, and Used in is computed from links in the documentation; a concept that no page uses fails the check, and the unused entry for the queuing formula is removed; UUIDv7 and C4 are linked at first use on the pages that mention them.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Link Fun Facts and the cover note to the bibliography'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0021; ADR-0020; NFR-DOC-01'
                            AcceptanceCriteria = 'Every fun fact has an explicit anchor, cites its sources by footnotes and ends with See also to its concept or decision, in English and Russian with the same keys and anchors; the concepts register links back to the stories; the references of the cover note point to bibliography entries; the pages are removed from the legacy list.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Document the replay constants and link them to the documentation'
                            Area               = 'Adapters'
                            Tags               = 'ADR-0021; ADR-0011'
                            AcceptanceCriteria = 'Every number literal with a meaning in ReplaySource is a named constant with a summary, its unit or no unit, the bibliography key of its source where it comes from a specification, a paper or a reference implementation, and a seealso href to an explicit anchor of the replay generator page: the weights of the two layers, the salt of the daily layer, the epoch, the golden gamma, the shifts and multipliers of the Mix13 finalizer and the conversion to a double (the shift 11 and 2^-53). The cosine weight ((1 - cos(pi x)) / 2) is a documented method with its source, and the stretch of [0, 1) to [-1, 1) is explained where it happens: their 1 and 2 are the form of the formula, not tuning values. They stay constants, not settings: changing one changes every price. A bit pattern that the source publishes in hexadecimal is written in hexadecimal as the source writes it, with the decimal value in a short comment on the same line; other numbers are written in decimal with _ between groups of three digits (coding.md, section 8; decision of the owner in the review of AB#53). The replay generator page lists the constants in a table with both forms and explains where they come from, the constants of FNV-1a included.<br><br>The same holds for the other magic numbers in src: the UUID length (16 bytes), the version (7) and the timestamp length (6 bytes) in SignalLog.Contracts/EventIds.cs, and the offsets and lengths of the traceparent parts in SignalLog.Contracts/Identifiers.cs. EventIds cites rfc-9562, the traceparent checks cite the W3C Trace Context recommendation and the currency summaries cite iso-4217 by key, and a page of the site cites each key too. The summaries of SourceKind and PriceType in SignalLog.Contracts point to ContractJson.Options, which sets their serialized form. Not in this story: the connection lifetime of the HTTP client is the setting Ingress__PooledConnectionLifetime since AB#60.<br><br>Section 8 of the coding standard describes constants from specifications and source keys in comments; the replay tests give the same prices as before, and a test pins known prices; links from code are checked as errors; build and tests pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Check external links every week'
                            Area               = 'Platform'
                            Tags               = 'ADR-0021; ADR-0004'
                            AcceptanceCriteria = 'A scheduled workflow checks every URL in sources.toml once a week with lychee, the action pinned to a commit SHA, and lists living sources whose accessed date is older than 180 days; a failure does not block pull requests; the workflow tests pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Turn all citation checks into errors'
                            Area               = 'Platform'
                            Tags               = 'ADR-0021; NFR-DOC-01'
                            AcceptanceCriteria = 'eng/docs/references-legacy.txt is empty and removed, and the warning mode is removed from check_references.py; every finding fails the docs workflow; the documentation standard and the references standard say so.'
                        }
                    )
                }
                @{
                    Type        = 'Feature'
                    Title       = 'Change workflow'
                    Area        = 'Platform'
                    Tags        = 'ADR-0002; ADR-0003; ADR-0004'
                    Description = 'Every change starts as a work item on the board and ends when its owner closes it by hand: implementation, evidence in the work item, green pull request, review with a resolved thread on every file, squash merge, deployment and the result recorded in the work item.'
                    Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/standards/change-workflow.md')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Publish the change workflow standard'
                            Area               = 'Platform'
                            Tags               = 'ADR-0002; ADR-0003'
                            AcceptanceCriteria = 'docs/standards/change-workflow.md (English) describes the lifecycle, conventions, PR description, work item rules, review gate and safeguards, is in the site navigation and linked from the branching standard; the pull request template has What / Acceptance criteria / Checks sections with AB# in the description; board column descriptions match the workflow; strict site build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Extract shared change functions into a PowerShell module'
                            Area               = 'Platform'
                            Tags               = 'ADR-0003; ADR-0004'
                            AcceptanceCriteria = 'eng/scripts/SignalLog.Change.psm1 holds the shared steps (work item create and state, evidence and result comments, blob checks, signed commit, pull request, checks, review gate, merge wait, deployment wait, result checks); a change script contains only its parameters and result checks; the module parses and its tests pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Require all files viewed before merging to main'
                            Area               = 'Platform'
                            Tags               = 'ADR-0002; ADR-0004'
                            AcceptanceCriteria = 'A ruleset on main requires a pull request, allows squash merges only and requires the CI checks and the review/all-files-viewed status; the review gate sets that status only when every file of the pull request is Viewed by the owner; a new push resets it.<br><br>GitHub settings as code: the main-protection ruleset and the repository merge settings (squash only, delete_branch_on_merge = true, which is today switched on by hand) are described in the repository and applied by one idempotent script under eng/github.<br><br>The settings script has a drift check mode that applies nothing and lists every difference between the repository description and GitHub, with a non-zero exit code when there is one.<br><br>The ruleset requires the status checks pr-title, build (ci.yml) and review/all-files-viewed; check names are unique across workflows: the job build in docs.yml is renamed site.<br><br>The meaning of require_extra_approval_for_unattributed_changes in the ruleset is found in GitHub documentation and the chosen value is recorded with its source and the date checked.<br><br>The header comment of .github/workflows/ci.yml names the required checks as they are actually configured.<br><br>Section 9 (Enforcement) of docs/standards/branching-and-release.md matches the configuration: the PR title check is in place (no longer planned), the required checks and the review gate are listed, and it links the change workflow standard.<br><br>eng/azure-devops/boards.settings.psd1 lists the User Story "Update the cover note" (AB#19) under the Feature "Documentation site" with its tags and acceptance criteria as on the board, so the board settings describe every work item that exists.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Renew the Azure DevOps token during long change runs'
                            Area               = 'Platform'
                            Tags               = 'ADR-0003'
                            AcceptanceCriteria = 'The change module takes a new Azure DevOps token from the Azure CLI when the current one is 30 minutes old and, once, when Azure DevOps answers with a sign-in page instead of JSON, then repeats the request; a second sign-in page stops the run with a clear message instead of property errors; a token given for tests is never replaced; Pester tests cover these cases and pass locally and in CI; the change workflow standard lists the safeguard.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Stop a resumed change run when the pull request does not carry the staged files'
                            Area               = 'Platform'
                            Tags               = 'ADR-0003'
                            AcceptanceCriteria = 'When Invoke-Change finds the pull request of a change already open, it fetches the branch and, before it waits for CI and the merge, checks that every file of the change has its verified blob on the branch and that the branch changes no other file; any difference stops the run and lists the files; Pester tests cover a matching branch, an earlier blob, a missing file, an extra file, a failed fetch and the resumed Invoke-Change path, and pass locally and in CI; the change workflow standard describes the check.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Apply a change from the working copy on its branch'
                            Area               = 'Platform'
                            Tags               = 'ADR-0003; ADR-0004'
                            AcceptanceCriteria = 'A start script built on Start-Change makes the work item Active, updates main and checks out the change branch, refusing to leave uncommitted changes behind; with FromWorkingTree, Invoke-Change takes the files from the working copy on that branch instead of a staging folder, after checking that the branch is checked out with no commits beyond main, that the files match the verified baseline on origin/main, and that the working copy holds exactly the files of the change with their verified blobs and nothing else; Invoke-SolutionCheck runs the build job of ci.yml locally with the build and the banned API probe free of persistent build servers; Pester tests cover these cases and pass locally and in CI; the change workflow standard and the cover note describe branch mode.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Review every file through resolved review threads'
                            Area               = 'Platform'
                            Tags               = 'ADR-0002; ADR-0004'
                            AcceptanceCriteria = 'A workflow review-threads runs on every push to a pull request to main, with its own GITHUB_TOKEN (pull-requests: write, contents: read) and no personal access token, and opens one file-level review thread per changed file, Dependabot pull requests included.<br><br>On a later push it opens a new thread only for a file whose content (git blob) changed after its thread was resolved, replies in a thread that is still open when its file changes, leaves files with unchanged content alone and resolves its own threads of files that left the pull request; threads of people are never touched; running it again changes nothing.<br><br>The main-protection ruleset requires conversation resolution and the checks pr-title, build and review-threads; the commit status review/all-files-viewed, eng/github/Watch-ReviewGate.ps1 and the Viewed functions of the change module are gone; Initialize-GitHubSettings.ps1 -Check reports no difference after the change.<br><br>The plan of the workflow is a function covered by Pester tests (new pull request, unchanged, changed after resolution, changed while open, reverted, deleted file, file left the pull request, threads of people); staging mode can delete a file; all Pester tests pass locally and in CI.<br><br>ADR 0002 revision 3 records the decision with the options considered and its sources; the change workflow standard, the branching standard, the cover note, the pull request template and the board column descriptions describe the new gate; strict site build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Run the tooling tests in their own process'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004'
                            AcceptanceCriteria = 'The PowerShell tooling tests (eng/scripts/tests, eng/github/tests) run from the change module in a new pwsh process without the profile (Invoke-ToolingTest), so modules left in the session by earlier change scripts cannot change the result; Invoke-SolutionCheck runs them as its last step, like the build job of ci.yml, and fails on failed tests although Invoke-Pester exits 0, reading the result line instead.<br><br>Copy-ChangeTestTree builds the test copy for staging mode in the module: the files git knows in the working copy, the staged files with .github staged as github, without the files the change deletes, replacing an earlier copy; staging scripts no longer copy files themselves.<br><br>Pester tests cover the command line (both folders, a quoted path), the result line, a missing result, a real run in a new process, the solution check step and the test copy; with the nested-module situation of AB#33 recreated, Invoke-Pester in the session fails 3 tests and Invoke-ToolingTest passes all; all Pester tests pass locally and in CI.<br><br>The change workflow standard explains why the tooling tests run in their own process; strict site build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Write down the C# coding standard'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; ADR-0012; ADR-0017'
                            AcceptanceCriteria = 'docs/standards/coding.md records the C# rules of the project and, for each, whether the build, dotnet format or the review enforces it: layout and usings, guard clauses followed by a blank line, explicit types, naming, sealed types and records, decimal prices, TimeProvider, UUIDv7 ids, regular expressions, async and cancellation, logging, comments, tests and suppressions; the rules match .editorconfig, Directory.Build.props and BannedSymbols.txt; the page is in the site navigation, the cover note and the concepts page link it, and the strict site build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Move the coding rules from review to the build'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004'
                            AcceptanceCriteria = 'The 16 rules of the coding standard that built-in .NET analyzers can check fail the build: the code-style options in .editorconfig use the severity suffix :warning, and CA1062, CA2007, CA1031, SYSLIB1045, IDE0005 and IDE2003 are warnings; a naming rule requires the Async suffix in src.<br><br>Tests are exempt from CA2007, CS1591 and the Async suffix, with a comment that says why; GenerateDocumentationFile is on in Directory.Build.props.<br><br>The 13 current violations are fixed; every rule moved has a probe in Appendix A of the coding standard, and its Enforced by entry says Build; the solution check and CI pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Run two changes at once in two working copies'
                            Area               = 'Platform'
                            Tags               = 'ADR-0002; ADR-0003'
                            AcceptanceCriteria = 'Two changes can run at the same time in two working copies (git worktree) of one repository: Update-MainBranch fetches origin/main, then switches to main and pulls in the copy that has main checked out, or detaches HEAD at origin/main when another copy has main; Start-Change creates a new change branch from origin/main and works from a detached HEAD; Test-ChangeBranch names a detached HEAD in its message; Pester tests cover the copy that owns main, the second copy, a single copy, a failed fetch and the start from a detached HEAD; docs/standards/change-workflow.md describes the two copies, the rule that two open changes share no file, locks and merge order; boards.settings.psd1 carries the acceptance criteria of AB#50 and AB#53 that are on the board; the tooling tests pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Fail the build on lambdas that can be static (IDE0320)'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004'
                            AcceptanceCriteria = 'IDE0320 (a lambda or an anonymous method that captures nothing is static) fails the build: Directory.Build.props adds IDE0320 to WarningsAsErrors with a comment that names dotnet/roslyn#76222, the bug that keeps IDE0320 at the severity Hidden; .editorconfig keeps csharp_prefer_static_anonymous_function = true:warning with a comment that the workaround needs the explicit severity.<br><br>Appendix A of the coding standard has the probes: the build fails on a lambda that captures nothing, and it does not without the explicit severity; the probe also runs on the owner''s Windows machine. The rule says Build, and the entries for IDE0003 and IDE0049 give the reason that they stay with dotnet format (Microsoft Learn: they only surface in the IDE).<br><br>The analyzer time of IDE0320 from -p:ReportAnalyzer=true is recorded; there are no current violations; the solution check and CI pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Log through the LoggerMessage source generator'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; ADR-0007'
                            AcceptanceCriteria = 'ReplayAdapter logs through a static partial method marked [LoggerMessage] instead of the LoggerMessage.Define delegate, the only use of LoggerMessage.Define in src; the message, event id and level stay the same.<br><br>BannedSymbols.txt bans the overloads of LoggerMessage.Define without LogDefineOptions with a message that points to [LoggerMessage]; the overloads with LogDefineOptions stay allowed, because the source generator emits them and the banned-API analyzer also checks generated code (banning the whole type breaks the build of every [LoggerMessage] method). The banned-API probe (eng/Test-BannedApi.ps1) has a banned call and the allowed ones; Appendix A of the coding standard records the probes.<br><br>Section 12 of the coding standard requires the [LoggerMessage] source generator, cites Microsoft Learn (High-performance logging in .NET) by footnote to the bibliography, its example uses [LoggerMessage] and its Enforced by entry says Build; the sentence added in AB#50 about the recommendation is replaced.<br><br>The solution check and CI pass; the strict site build and check_references.py report no errors.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Debug a PowerShell script in its own process in VS Code'
                            Area               = 'Platform'
                            Tags               = 'ADR-0003'
                            AcceptanceCriteria = 'A long script such as a publish script, which waits for the merge and the deployment, no longer blocks debugging another script in the same VS Code window. .vscode/launch.json holds three PowerShell configurations: the current file in the PowerShell Extension terminal, as F5 runs it today; the current file in a temporary extension terminal of its own (createTemporaryIntegratedConsole); and attaching the debugger to a pwsh process that runs in another terminal. .gitignore ignores .vscode/settings.json, so personal VS Code settings such as azureFunctions.projectSubpath never show up as a change in the working copy (the line in .git/info/exclude did not work, because the exception for the file in .gitignore wins). docs/standards/change-workflow.md says where to run a long script and how to debug another one beside it, with sources. A Pester test reads launch.json and checks the three configurations and the .gitignore rule.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Commit a change whose deletions are already staged'
                            Area               = 'Platform'
                            Tags               = 'ADR-0003'
                            AcceptanceCriteria = 'In branch mode the publish script commits a change whose deleted files are already staged as deleted, as Visual Studio and VS Code stage a deletion, as well as one whose deleted files are deleted only on disk. New-SignedCommit stages added and changed files with git add and deleted files with git rm --cached --ignore-unmatch (Add-ChangeFile), because git add stops on a path that is in neither the working copy nor the index and then stages nothing (AB#71: "pathspec ... did not match any files"). A Pester test runs both kinds of deletion in a Git repository in the temp folder and fails on the old git add. change-workflow.md says that both kinds count.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Deploy the function apps separately from the infrastructure'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; ADR-0005; ADR-0016; ADR-0023'
                            AcceptanceCriteria = 'The code of the function apps reaches prod apart from the infrastructure, as ADR 0023 ''Deployment pipelines'' decides; ADR 0016 gets a revision that points to it. iac.yml runs only for infra/** and itself, keeps the what-if and the approval, and no longer publishes code. A new workflow functions.yml runs on main for the projects of the function apps, contracts/schemas, Directory.*.props and global.json, builds each app, publishes its package to /api/publish of the app with a Microsoft Entra token and waits for the deployment to succeed, then checks that each app lists its functions; it asks no one to approve. It signs in as a new identity id-signallog-github-prod-code from the GitHub Environment prod-code, which admits only main, with a custom role that may only read the sites and the stack, publish code and list functions: no host keys, no app settings, no other resources. The subscription baseline deploys the identity and the role, and repository.settings.psd1 the GitHub Environment. Before the publish step leaves iac.yml, a deployment of the stack alone is shown to keep the deployed packages (Send-TestTick.ps1 passes after it). change-workflow.md says that a change that needs both a new resource or app setting and code goes as two pull requests, infrastructure first. Pester tests cover the role, the identity and both workflows.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Keep the Azure DevOps token out of the output of the change module'
                            Area               = 'Platform'
                            Tags               = 'ADR-0003'
                            AcceptanceCriteria = 'Initialize-ChangeContext returns the context of the change module without the Azure DevOps token. The module keeps the token in a private variable and builds the Authorization header for each request to Azure DevOps, so the context shows no token on the console when a caller leaves out | Out-Null, and no token in the output of Format-List or ConvertTo-Json, also after the token is renewed. The Claude-Session trailer of the commit and the last line of the pull request description come from the optional field Session of a change, which holds the https URL of the Claude session that made the change; a change without Session gets neither, a Session that is not an https URL stops the run before the work item changes, and no fixed session URL remains in the module. Pester tests cover the output of the context, the header that is sent, and a change with a Session, without one and with an invalid one; they fail on the module of 1b60518 and pass on LF files and on a copy with CRLF line endings, locally and in CI.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Make changes on agent branches and switch stories in one local folder'
                            Area               = 'Platform'
                            Tags               = 'ADR-0002; ADR-0003; ADR-0027'
                            AcceptanceCriteria = 'docs/adr/0027-agent-branches-and-local-folders.md is Accepted. Part 1: an agent writes only to the branch of its story on GitHub. Part 2: the owner has one local folder with a branch per story, and switches and presses F5 in one IDE; a bare repository with worktrees comes only when it is really needed. The ADR has the weighted evaluation with its sensitivity, the safety rules, and the experience of AB#99 and AB#101 in its consequences. docs/adr/README.md, the site navigation, docs/index.md and docs/note.md list it.<br><br>eng/git-hooks/post-checkout is executable in git and has LF line endings on every machine (.gitattributes). After a switch of branches it prints the branch, warns about uncommitted changes, and runs npm ci or dotnet restore when the packages differ between the two commits. It is enabled once with git config core.hooksPath eng/git-hooks.<br><br>docs/standards/change-workflow.md describes the branch of a story as the only way to make a change: a wip: commit in place of a stash, no force push, the merge of origin/main by the agent, the hook and its limits. The modes that write into the working copy of the owner are removed from the standard. docs/standards/branching-and-release.md agrees with it.<br><br>The standards and the pull request template agree on the word before AB#: the description ends with Resolved AB#id, and no word that closes the work item stands there.<br><br>The strict build of the site, check_references.py and the tooling tests pass. The owner enables the hook and sees its output on one switch of branches.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Deploy the infrastructure, the functions and the web UI in order with one workflow'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; ADR-0016; ADR-0023'
                            AcceptanceCriteria = 'One workflow, .github/workflows/deploy.yml, deploys prod. It runs on a push to main that changes a path of any of the three parts (the union of the paths that iac.yml, functions.yml and web.yml have today) and by hand, with two inputs: what to deploy (all, iac, functions or web) and an optional ref. The ref must be a commit of main; a manual run with an earlier commit is the rollback.<br><br>The parts are deployed in the order iac, functions, web, each only if the plan of the run names it. iac.yml, functions.yml and web.yml are reusable workflows that deploy.yml calls. A part that the plan leaves out does not hold up the parts after it; a part that failed, was cancelled, was rejected or was not approved in time does: nothing after it is deployed.<br><br>On a push, the plan compares the commit with the last commit of main that was deployed successfully for each part, not with the previous commit, so the changes of a run that failed or that GitHub cancelled in the queue are not lost. The record of that commit is a GitHub deployment on the environment of the part. A part whose last attempt failed, or that has no record, is deployed again. The summary of the run shows what is deployed and why. No new third-party action is used.<br><br>Runs are in one concurrency group, deploy-prod, that never cancels a running deployment; no workflow that deploy.yml calls uses that group, so a run cannot wait for itself.<br><br>The checks of a pull request (what-if in iac.yml and ci.yml), the GitHub environments prod-plan, prod, prod-code and prod-web and their federated identities stay as they are. web.yml stops with a clear error when an output of the stack is missing, which az prints as None.<br><br>ADR 0023 has a revision with the options, the limits of GitHub Actions with their sources and the consequences. ADR 0016 is Accepted, and its revision 8 says which statements of its earlier revisions deploy.yml changes. change-workflow.md says that infrastructure and code go in one pull request and the pipeline keeps the order; its section 4 and the pull request template use Before, After and How. Pester tests cover the plan and the workflows; actionlint, the strict build of the site and check_references.py pass.<br><br>After the merge, the run of deploy.yml on prod shows in its summary what it deploys and why, and the parts run in order: iac after the approval of the owner, then functions, then web with its checks.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Catch a function app that does not start before and after its deployment'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; ADR-0023'
                            AcceptanceCriteria = 'The cause is written down: on 2026-12-25 the package update #132 left the ingress on prod unable to start from 14:16 to 20:46 (Istanbul time). SignalLog.Observability.dll referred to version 11 of Microsoft.Extensions.Configuration.Abstractions, which was not in the package of the ingress. CI and the deployment were green, because the deployment only compares the list of functions.<br><br>Before the merge: ci.yml publishes each of the four function apps (ingress, ingestion, adapters and API) as functions.yml does and proves that its worker starts from the published files, with the settings that select the code paths of prod, including the export of the metrics to Azure Monitor. A missing or wrong assembly fails the pull request, also a pull request of Dependabot, and the message names the app and the assembly. The check needs no emulator and no secret.<br><br>The check fails on the packages of commit 191cbe1 (#132) and passes on the current main.<br><br>After the deployment of the code: functions.yml proves that each app started with the new package, not only that it lists its functions, and the run fails with the name of the app if one does not start in time. The check stores no tick, does not start the live demo and gives the identity of the pipeline no more rights than it needs; every new right is named in the pull request for the owner to approve.<br><br>The way to see the start on Flex Consumption, where an app without requests has no instance, is chosen from Microsoft Learn and a trial, with the reasons in a revision of ADR 0023.<br><br>Pester tests cover the workflows and the scripts; actionlint, the strict build of the site and check_references.py pass.<br><br>After the merge, the run of deploy.yml on prod shows the check of the four apps in its summary.<br><br>Not in this story: alerts on a failing app, an automatic rollback, tests of the whole chain in CI.'
                        }
                    )
                }
                @{
                    Type        = 'Feature'
                    Title       = 'Domain knowledge base'
                    Area        = 'Architecture'
                    Tags        = 'ADR-0011; ADR-0014; ADR-0017'
                    Description = 'Domain pages under docs/domain (glossary, model, time and delivery, tenors, market data sources, market conventions) stay accurate: every fact has a primary source with the date checked, inferences are marked, open questions are tracked and closed.'
                    Links       = @('https://github.com/AlexeyGane/signallog/tree/main/docs/domain')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Resolve the London TTF listing question'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0011; ADR-0014'
                            AcceptanceCriteria = 'docs/domain/market-data-sources.md states, with ICE as the source and the date checked, that ICE Futures Europe launched Dutch TTF futures (IFEU, code TFN) on 2023-02-20 as a mirror of ICE Endex outside the EU Market Correction Mechanism, and what ICE shows for the contract today; the open question is closed or narrowed to what remains unknown (for example, liquidity); the instrument identifiers for the two venues stay distinct; strict site build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Correct the session anchor zone of ICE futures'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0017'
                            AcceptanceCriteria = 'docs/domain/market-conventions.md gives the TTF (NDEX TFM) session in the zone ICE anchors it to, with an ICE source and the date checked, instead of "20:50-18:00 New York (inferred anchor)": on 2026-11-06 ICE shows 00:50-22:00 London and 19:50-17:00 New York, an hour earlier in New York than on 2026-10-30, so the anchor is European, not New York; the Brent and JKM rows are checked the same way and confirmed or corrected; the New York inference in docs/domain/time-and-delivery.md, the glossary example and the open question on the anchor zone are corrected or closed; an example in an ADR or business rule that turns out wrong is changed by a numbered revision, not rewritten; strict site build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Show the unit of every number in the documentation'
                            Area               = 'Platform'
                            Tags               = 'BR-PRICE-01'
                            AcceptanceCriteria = 'The day-ahead example on the tenors page shows its currency and unit (EUR/MWh); a search of the documentation finds no other price, tick size or quantity whose unit is missing from the number itself, its column header or its row label; the documentation standard has a writing rule for it; the strict site build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Remove the former employer data from the market data sources page'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0011; BR-SRC-02'
                            AcceptanceCriteria = 'docs/domain/market-data-sources.md no longer says which data of a former employer the author saw or what it contained.<br><br>Section 5 is renamed "Requirements from energy data formats" and keeps its requirements (units and currencies per product, effective-dated hub codes, delivery periods as start and end dates, IEC 62325) without that origin.<br><br>The link in docs/note.md points to the new anchor of section 5.<br><br>A search of the repository finds no other description of former employer data; BR-SRC-02 keeps its general rule.<br><br>The strict site build and eng/docs/check_references.py pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Decide the market activity model and the load targets'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0000; ADR-0011; ADR-0024; ADR-0026'
                            AcceptanceCriteria = 'docs/legal/data-sources.md lists every source of market data that SignalLog uses or considers (ADR 0011, NFR-LEGAL-01): what it is used for, the address of its terms, what they permit, what SignalLog publishes from it and how exactly, and the date of the review. Databento is for internal calibration only. The open question of docs/domain/market-data-sources.md whether derived statistics may be published is closed, and the glossary term Calibration parameters covers licensed sources.<br><br>docs/adr/0026-market-activity-model-and-load-targets.md is Proposed and follows the template. The model counts trades, not quotes: a coefficient k per instrument against a measured public benchmark, a profile of the day anchored to the venues, and bursts as a hypothesis. The targets for four instruments are 15 to 25 trades per second on average, 40 to 70 in a busy hour, and 400 to 700 in a burst until calibration.<br><br>The ADR describes the two modes of the live demo that a visitor chooses, realistic load and peak, with the target, the cap in ticks per second and the monthly cost of each. It decides the packing of ticks by level, without implementing it: packing is a condition of the peak mode, the Service Bus queue absorbs a burst instead of more RU/s, demo ticks get a short time to live, and the caps are settings. The cost section uses the retail prices of Azure and the measured duration and telemetry per tick of ingress and ingestion from Application Insights. ADR 0024 gets a revision for the choice of the mode.<br><br>docs/domain/market-activity-model.md explains the model with rounded parameters and open sources cited by key; the repository holds no number taken from Databento. docs/adr/README.md, the site navigation, docs/index.md, docs/domain/README.md and docs/note.md list the new pages; the strict build of the site, check_references.py and the tooling tests pass. Nothing is run or changed on prod.'
                        }
                    )
                }
                @{
                    Type        = 'Feature'
                    Title       = 'Supply chain security'
                    Area        = 'Platform'
                    Tags        = 'ADR-0002; ADR-0004; NFR-SEC-03'
                    Description = 'Dependencies, actions and code are checked before they reach main: Dependabot, NuGet audit, secret scanning with push protection, actions pinned by SHA and CodeQL code scanning.'
                    Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/requirements/nfr.md#nfr-sec-03')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Run CodeQL code scanning'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; NFR-SEC-03'
                            AcceptanceCriteria = '.github/workflows/codeql.yml analyses C# (build mode none) and the GitHub Actions workflows with the security-extended query suite on every pull request, on push to main and weekly; actions are pinned by full commit SHA to a release at least two weeks old; the job names are unique across workflows; GitHub default setup for code scanning is off; the first analysis on main uploads results to code scanning; the cover note no longer shows CodeQL as planned.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Keep the CodeQL action steps on one version'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; NFR-SEC-03'
                            AcceptanceCriteria = 'Both CodeQL steps in .github/workflows/codeql.yml (init and analyze) use github/codeql-action at the same commit, v4.39.3, its SHA taken from the action''s own repository; .github/dependabot.yml puts every github/codeql-action step in one group, so Dependabot updates them in a single pull request; a Pester test in CI checks every workflow: each action is pinned to a full commit SHA and all steps of one action use the same commit, and it fails on the codeql.yml of pull requests #33 and #34; ADR 0004 records the rule and its reason; CodeQL passes on the pull request; strict site build passes.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Drop the stale version from the JsonSchema.Net comment'
                            Area               = 'Platform'
                            Tags               = 'ADR-0012'
                            AcceptanceCriteria = 'The comment above JsonSchema.Net in Directory.Packages.props no longer names a version and release date, which went stale when Dependabot moved the package from 9.4.1 to 9.6.0 (#36); it names what the package is for and that Dependabot keeps the version current; no other comment in Directory.Packages.props names a version; CI build and tests pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Lock the workflow dependencies with a lockfile'
                            Area               = 'Platform'
                            Tags               = 'ADR-0004; NFR-SEC-03'
                            AcceptanceCriteria = 'ADR 0004 gets a revision: every workflow under .github/workflows is onboarded to .github/workflows/actions.lock, which the GitHub CLI extension gh actions-lock generates and nobody edits by hand; uses: lines name a release tag with its full version (v7.0.1), or the major tag where the action publishes no other; the options weighed (SHA only, SHA and lockfile, tags and lockfile), the reasons, the consequences and the review triggers (gh-actions-lock 1.0, a change of the lockfile format) are recorded with footnotes, and NFR-SEC-03 and ADR 0020 no longer say that actions are pinned by SHA.<br><br>The build job of ci.yml installs gh-actions-lock at a pinned version and runs gh actions-lock --verify, so a pull request with a stale lockfile or an action missing from it fails. The Pester tests of the workflows check that every uses: line names a tag, not a branch or a SHA, that every workflow and each of its actions has an entry in actions.lock, and that all steps of one action use the same version; they fail on a workflow with an action missing from the lockfile.<br><br>The Actions settings of the repository are described in eng/github/repository.settings.psd1 and applied by Initialize-GitHubSettings.ps1 with its drift check: the policy that requires a full-length commit SHA stays on, because onboarded workflows satisfy it, and the Require lockfile policy is on if GitHub offers it to a repository on the Free plan; if it does not, the ADR says so with its source and the CI check is the guard. Dependabot keeps updating the actions: its pull request changes the tag and the lockfile entry together.<br><br>The publish script checks that CI on main passes with the lockfile, that gh actions-lock --verify passes on main and that the drift check of the GitHub settings reports no difference.'
                        }
                    )
                }
                @{
                    Type        = 'Feature'
                    Title       = 'Public demo'
                    Area        = 'Architecture'
                    Tags        = 'ADR-0024'
                    Description = 'Anyone with the link to the web UI watches live prices and runs fault scenarios on production within quotas, so a potential employer sees how SignalLog behaves when a function fails, a provider goes silent or bad messages arrive. The live demo starts on demand and stops when nobody watches, so its cost stays within the budget (ADR 0024).'
                    Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/adr/0024-public-demo-and-cost-guard.md')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Decide the public demo, its fault scenarios and its cost guard'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0000; ADR-0005; ADR-0013; ADR-0015; ADR-0024'
                            AcceptanceCriteria = 'docs/adr/0024-public-demo-and-cost-guard.md ''Public demo, fault injection and cost guard'' is Accepted, with drivers, considered options and consequences, and records these decisions.<br><br>Access: anonymous visitors read the prices and the Query API, start the live demo and run fault scenarios from a fixed catalog on the server, with no input of their own; they do not sign in. The role SignalLog.Admin (Entra ID) alone controls the adapters (ADR 0013), the kill switch of the demo, the invite codes and the limits. The role SignalLog.Viewer is dropped.<br><br>Live demo lease: a lease expires 3 minutes after its last heartbeat and never runs longer than 60 minutes; a visible tab sends heartbeats while its visitor isn''t idle for 15 minutes (Page Visibility API); the server enforces the window, the length and the quotas, so faked heartbeats gain nothing. A timer function turns the replay adapter and the scenario generators off when no lease is active; the budget alert can call the same kill switch.<br><br>Quotas: every source of access has its own quota of demo minutes: an invite code made for one CV (minutes per day, a total and an expiry date), a channel code such as LinkedIn (minutes per day) and the bare link without a code (a small number of minutes per day). A global daily cap stays over all of them. A source whose quota is spent gets HTTP 403 and does not fall back to the quota of the bare link. A code is random (128 bits), only its hash is stored, and it grants nothing but starting the demo. The web UI shows the minutes left; a spent code for one CV offers a button that grants more minutes at once, within limits per day and in all; holders can''t reset a quota. Every number of the demo is a setting that the Admin changes without a deployment; the ADR gives the first values.<br><br>Fault scenarios: shared by everyone on the site, one at a time, with a cooldown and an hourly limit, and a banner shows the running scenario and its end. They are emulated by flags with an expiry that the functions read, never by stopping real resources. The catalog names at least: a poison message that goes to the dead-letter queue; a silent adapter that makes prices stale (ADR 0018); a duplicate, an out-of-order and a late tick; a bounded burst. Anyone can end the running scenario early. What the visitor sees is counted from events with their times; ''Start over'' moves the starting point in the browser only, with no reset on the server. Data made by scenarios is marked as demo data; events expire, and a timer removes dead-lettered demo messages after a scenario, never real ones.<br><br>Platform limits, each with a cited source (sources.toml, footnotes): API Management Consumption has no rate-limit-by-key or quota-by-key, so per-source limits live in the functions; Azure SignalR Service Free allows 20 concurrent connections and 20,000 messages per unit per day, counted per receiving connection, so the UI receives one batched snapshot every one to two seconds and falls back to polling the Query API when push is not available.<br><br>Cost: the ADR estimates the cost of one hour of live demo from the Flex Consumption billing (execution time, executions, the minimum billable period of 1,000 ms) and records instance memory of 512 MB for the function apps adapters and ingress; the size for ingestion is decided by the story ''Ingestion handles a high tick rate''. ADR 0000 records the demo as a cost line with its ceiling.<br><br>Revisions: ADR 0015 revises D3 (public reads, sign-in only for Admin, batched push); ADR 0005 revises the human users (anonymous visitors and Admin; invite codes are not identities); ADR 0013 notes that visitors emulate an adapter outage through a flag and only Admin controls the real adapters.<br><br>The consequences name the follow-up stories, first: showing everyone the ticks of the adapters with the latest prices and a bar chart per instrument; starting the live demo with the quota of the bare link; invite codes; Admin sign-in with Entra ID; batched push through SignalR; the fault scenarios one by one; instance memory of 512 MB. docs/adr/README.md, the navigation, docs/index.md and docs/note.md list ADR 0024; boards.settings.psd1 has the feature and the story; the strict build of the site and check_references.py pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Host the Query API'
                            Area               = 'Api'
                            Tags               = 'ADR-0005; ADR-0006; ADR-0010; ADR-0016; ADR-0024'
                            AcceptanceCriteria = 'The environment template deploys the function app func-signallog-api-<env>-<suffix> on Flex Consumption with instance memory of 512 MB and at most 2 instances (ADR 0024, ADR 0000); its system-assigned identity has Cosmos DB Built-in Data Reader on the database only, and its app settings name the account endpoint and the database. function-app.bicep takes the instance memory as a parameter (512, 2048 or 4096 MB); the function apps adapters and ingress move to 512 MB, the ingestion stays at 2048 MB.<br><br>App Service authentication on the app accepts only tokens of the identity of API Management for a new app registration SignalLog Query, as the ingress does (ADR 0005); eng/azure/Initialize-QueryApplication.ps1 creates or updates it and prints its client ID, which prod.bicepparam names as queryClientId.<br><br>API Management gets an API query-v1 with the URL suffix query/v1 and two anonymous GET operations, prices/latest and instruments/{instrumentId}/bars, without a subscription key; its policy allows CORS only for the origin of the Static Web App of the environment and for the local Vite server, limits concurrency, and signs in to the backend with the managed identity of API Management. The stack outputs the base URL of the API as queryUrl.<br><br>functions.yml does not publish the app yet: the output functionApps gets the project src/SignalLog.Api in the story that adds its code.<br><br>ADR 0016 gets revision 7 (the Query API in the environment template, instance memory per app); infra/README.md describes the app, the API and the script; new facts cite their sources by key in sources.toml with footnotes. Pester tests cover the template (memory per app, the reader role, the API, its operations and its policy) and the script; bicep build passes for main.bicep and prod.bicepparam; the what-if of the pull request shows the new resources and the memory of adapters and ingress.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Serve the latest prices and bars from the Query API'
                            Area               = 'Api'
                            Tags               = 'ADR-0008; ADR-0012; ADR-0014; ADR-0024'
                            AcceptanceCriteria = 'SignalLog.Api has two anonymous HTTP functions behind App Service authentication (only API Management reaches them, AB#80), without the route prefix api: GET v1/prices/latest returns the latest price of every instrument and price type from latest-prices, with its currency, unit, event time and source kind; GET v1/instruments/{instrumentId}/bars returns OHLC bars of the price type LAST from price-ticks.<br><br>Bars: interval 1m, 5m or 15m (default 1m) and limit 1 to 500 (default 120); the newest bars that hold at least one tick, oldest first, so the chart shows data when the replay adapter is off; each bar has its start in UTC on the boundary of its interval, open and close by the order key of ADR 0008 (event time, then event ID), high, low, the number of ticks, currency and unit. An unknown instrument gets an empty list; a bad interval, limit or instrument ID gets HTTP 400 with problem details (RFC 9457). The query reads only the partitions of the months it needs and states its request charge in the log.<br><br>The responses are part of the contract: JSON Schemas under contracts/schemas/query, C# types in SignalLog.Contracts, TypeScript types generated by npm run contracts; contracts/README.md describes them. The query code lives in a library with unit tests (aggregation, boundaries, order, validation) and an integration test against the Cosmos DB emulator; the document types and the client options of Cosmos DB are shared with the ingestion, not copied. Logs go through LoggerMessage.<br><br>The output functionApps of the environment template names src/SignalLog.Api, so functions.yml publishes it; after the deployment of iac.yml, functions.yml runs once by hand. infra/README.md drops the note that the app has no code; local.settings.example.json and the local platform cover the API. The publish script checks through the gateway: both operations answer HTTP 200 with a body that matches its schema, a bad interval gets HTTP 400, and the response to the site carries Access-Control-Allow-Origin.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Describe the Query API in OpenAPI'
                            Area               = 'Api'
                            Tags               = 'ADR-0012; ADR-0024'
                            AcceptanceCriteria = 'contracts/openapi/query-v1.json describes the Query API v1 in OpenAPI 3.0.3, the version that API Management supports in full: both operations with the operation IDs get-latest-prices and get-bars, the path parameter instrumentId with the pattern of ADR 0014, and the query parameters interval (1m, 5m or 15m, default 1m) and limit (an integer from 1 to 500, default 120). The bodies of the answers stay described by the JSON Schemas under contracts/schemas/query; contracts/README.md names both.<br><br>query-api.bicep imports the API from the document in place of the operations written by hand, and the policy of the API checks the path and query parameters with validate-parameters before it calls the backend, so a bad interval, limit or instrument ID gets HTTP 400 from the gateway and the function is not called. iac.yml runs on changes to contracts/openapi.<br><br>A test in SignalLog.Contracts.Tests fails when the document and QueryRoutes or BarParameters disagree: routes, parameter names, intervals, defaults and the limit. npm run contracts generates the interval names, the defaults and the limit for the web UI from the document, and CI checks that the generated file is current.<br><br>The publish script checks through the gateway: interval=2m, limit=501 and a bad instrument ID get HTTP 400 from the gateway, not from the function; valid requests of both operations still get HTTP 200 with a body that matches its schema.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Start the live demo from the web UI within the quota of the bare link'
                            Area               = 'Api'
                            Tags               = 'ADR-0013; ADR-0024'
                            AcceptanceCriteria = 'The web UI has a button "Start live demo". It starts the live demo, shows the minutes left today, and polls the latest prices every 10 seconds from a visible tab while the demo runs; the notice of frozen prices disappears when the prices are fresh.<br><br>Lease (ADR 0024): one lease per source of access; today the only source is the bare link, so every visitor joins the running lease. A heartbeat once a minute from a visible tab whose visitor has not been idle for 15 minutes extends it; it expires 3 minutes after the last heartbeat and never runs longer than 60 minutes. On every start and heartbeat the server checks the quota of the bare link (30 minutes per day) and the global cap (60 minutes per day, UTC day) and charges the minutes with a write conditional on the ETag; a spent quota gets HTTP 403 with the time the demo is available again. The lease lives in a Cosmos DB container demo with a time to live.<br><br>Replay: while a lease is active, the replay adapter publishes ticks every 10 seconds from a function on the Service Bus queue replay-demo; each run schedules the next message for the next 10-second slot, with the slot as the message ID and duplicate detection, and the chain stops by itself within 10 seconds after the lease ends. No anonymous endpoint writes to Azure Resource Manager; the timer ReplayAdapter and Set-ReplayAdapter.ps1 stay for the owner.<br><br>Settings and kill switch: the numbers of the lease and the quotas are app settings of the function app api; eng/azure/Set-LiveDemo.ps1 -State Off turns the demo off at once, and -State On turns it back on.<br><br>The gateway exposes the demo operations anonymously with CORS for the site and limit-concurrency, described in OpenAPI and checked with validate-parameters. ADR 0024 gets a revision (the message chain in place of the stop timer, one lease per source, the first quota of the bare link); infra/README.md describes the queue, the container and the script. Unit tests cover the lease, the quotas, HTTP 403 and the global cap; Vitest covers the button, the heartbeat rules and the polling; Pester covers the template and the script. The publish script starts the demo on prod, sees a fresh REPLAY price through the Query API within a minute, and sees the status report that the demo stopped after the lease ended.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Show prices that change every few seconds in the live demo'
                            Area               = 'Adapters'
                            Tags               = 'ADR-0011; ADR-0024; ADR-0026'
                            AcceptanceCriteria = 'Generator: a fast layer of noise (seconds and minutes) lies on top of the hourly and the daily layer, and the price stays a pure function of seed, instrument and time. The strength of the noise rests on open sources or is marked as an assumption; nothing derived from Databento is published. A test shows the share of ticks with a new price and how often the direction changes, before and after.<br><br>Rate: the live demo sends up to 5 ticks per second for all instruments together. The rate is an app setting with a cap of 10 in the code (ADR 0026, before packing), and every tick has its own event time. The way to send several ticks in a slot of 10 seconds is chosen by the owner from options with their cost in function time. The end of a lease and the kill switch stop the demo no later than before.<br><br>Web UI: while the demo runs, the page reads the latest prices every 2 seconds instead of 5, and the scale of the chart stays as the visitor left it.<br><br>Bars: it is written down whether the limit of 10,000 ticks per request is enough for the chart and the comparison at 5 ticks per second for 60 minutes (9,000 ticks per instrument), with the measured request units.<br><br>Documentation: docs/domain/replay-price-generator.md describes the fast layer, and ADR 0024 gets a revision if the description of the demo changes.<br><br>Under Aspire, 5 ticks per second hold for 10 minutes without errors and without a growing queue. The pull request is merged only after AB#109 is merged and checked on prod. The first run on prod at the new rate has a cost estimate and the approval of the owner.<br><br>Not in this story: packing, the modes realistic load and peak, ready-made minute bars, AB#108.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Ingestion handles a high tick rate'
                            Area               = 'Ingestion'
                            Tags               = 'ADR-0009; ADR-0015; ADR-0016; ADR-0026'
                            AcceptanceCriteria = 'Envelope: the generator collects the ticks of all instruments in one buffer and sends it after 250 ms, an app setting, or at 100 ticks, whichever comes first. One buffer is one HTTP request and one Service Bus message. Every tick keeps its own event ID, event time and trace context. A single tick is still accepted.<br><br>Bad ticks and duplicates: a tick that breaks the contract goes to the dead-letter queue on its own, with its reason; the good ticks of the same envelope are stored. A second delivery of an envelope stores no tick twice and loses none.<br><br>Store: price-ticks gets one document per tick, written in batches; latest-prices gets at most one write per instrument and batch, and only a newer tick replaces a price. The request units per tick are measured again and recorded in ADR 0026.<br><br>Rate: prod stays at 5 ticks per second. The owner checks 25 and 80 ticks per second locally under Aspire: the backlog returns to zero, and the numbers of ticks sent, accepted and stored agree.<br><br>Infrastructure: the subscription live-push is no longer in the template, in the local emulator or in the code. Alerts report dead-lettered messages and the size of the topic price-ticks.<br><br>Decisions: ADR 0009 is revised and accepted (envelope, dead-letter path, queue replay-demo, no live-push); ADR 0015 records that the page polls every 2 seconds and SignalR is postponed; ADR 0016 revision 9 changes the Confirmation; ADR 0026 records the packing as built.<br><br>After the deployment: one demo on prod at 5 ticks per second, with sent = accepted = stored and the request units per tick before and after.<br><br>Not included: the time to live of the ticks of the demo.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'A broken adapter floods the dead-letter queue'
                            Area               = 'Ingestion'
                            Tags               = 'ADR-0009; ADR-0026'
                            AcceptanceCriteria = 'Good ticks: while one adapter sends only bad ticks, the ticks of a second, healthy adapter are all stored, and their age stays within NFR-PERF-02.<br><br>Growth: the size of the topic price-ticks per minute is measured, and the time until the topic is full is recorded.<br><br>Alert: the time from the first bad tick to the email about dead-lettered messages is measured on prod.<br><br>Full topic: the behaviour when the topic is full, and the recovery after the dead-letter queue is emptied, are described and tested.<br><br>Decision: with these numbers the owner decides whether bad ticks stay on the topic price-ticks or get a queue of their own. ADR 0009 records the decision.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Keep the price table steady while the prices change'
                            Area               = 'Web'
                            Tags               = 'ADR-0015; ADR-0024'
                            AcceptanceCriteria = 'Columns: every column of the price table keeps its width before the demo, with an arrow up or down, and when the number of digits of a price, a change or an age changes. The longest values fit: the mark "expired", the age "59 min" and a change with two digits before the decimal point.<br><br>Decimals: a price always shows the decimals of the tick size of its product, 3 for TTF (0.005 EUR/MWh) and 2 for Brent (0.01 USD/bbl), as docs/domain/market-conventions.md lists them. PriceTable.tsx names no product.<br><br>Tick sizes: the page reads them from a JSON file and derives the decimals from them. A test in tests/SignalLog.Adapters.Tests compares the file with the products of ReplayOptions and fails when a product is in only one place or a tick size differs.<br><br>Direction: before the first move of a price there is no dash in front of it, because it reads as a minus sign; the place of the arrow stays reserved, so the price does not move when the arrow appears.<br><br>Phone: on a screen 360 pixels wide every cell keeps its place and its width in the same cases.<br><br>Checked in a browser with getBoundingClientRect, not only in jsdom, which has no layout: before the demo, after a move up, after a move down, after a change of the number of decimals, with "Show expired", and at the width of a phone.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Read the chart at a cost that does not grow with the database'
                            Area               = 'Platform'
                            Tags               = 'ADR-0008; ADR-0024'
                            AcceptanceCriteria = 'Cause: a measurement on the Cosmos DB emulator shows whether the missing index on the partition key /pk of price-ticks makes the read of the bars expensive, with the request units before and after the change on the same data.<br><br>Cost of a read: after the change, the request units of a month without ticks do not grow with the number of ticks of other instruments and months. The read of the chart of the live contract is measured on prod before and after, under the same conditions, and both numbers are recorded.<br><br>Cost of a write: the request units of a stored tick are measured before and after the change, and ADR 0008 records both.<br><br>Deployment: the progress of the index transformation on prod is read until it is complete. The page keeps showing prices and bars meanwhile.<br><br>Guard: a test fails when a container whose partition key is not /id does not index its partition key, and when infra/environment/modules/database.bicep and eng/local/cosmos-config.json index different paths of a container. It fails on the code before this story.<br><br>ADR 0008 gets a revision that explains why the partition key is indexed.<br><br>The change is merged only after the measurement of the state before it in AB#115. The folder eng/load does not change in this story.<br><br>Not in this story: minute bars that are ready to read, a higher throughput of the database.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Measure the limits of the system and publish what it can and cannot do'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0024; ADR-0026'
                            AcceptanceCriteria = 'Visitors: a script plays 5 to 50 visitors who read the prices as the page does, for 10 minutes on prod, and a group that opens the page at once after idle time. The result gives the number of visitors at which the first HTTP 429 or a slow answer appears, and the request units of a read of the latest prices.<br><br>Ticks: one controlled run of 10 minutes at 25 ticks per second on prod measures the request units of envelopes with several ticks, the latency, the telemetry and the cost. The realistic mode stays off: it still needs the rate limiter of ADR 0026.<br><br>Limit of the pipeline: a local run raises the rate above 80 ticks per second until something breaks, and names what broke first.<br><br>Each run on prod has the approval of the owner and an estimate of its cost beforehand. The number of ticks sent and stored agree after each run.<br><br>A page of the documentation site says what SignalLog can and cannot do: measured, computed and unknown numbers are marked as such, and each limit has the cost of removing it.<br><br>After the measurement of the visitors the owner decides whether one instance of the API stays ready all the time, about USD 5 a month.<br><br>Not in this story: the peak mode, a rate limiter, minute bars that are ready to read.'
                        }
                    )
                }
                @{
                    Type        = 'Feature'
                    Title       = 'Reference data and market calendars'
                    Area        = 'Architecture'
                    Tags        = 'ADR-0008; ADR-0014; ADR-0017; ADR-0019; ADR-0025'
                    Description = 'Facts about venues, products and their calendars live as reviewed reference data, not in code: business day calendars that expiry rules name by ID, trading calendars with sessions, early closes and special closures, and the status of a market when it stops trading without notice. The replay source uses them to name the contracts that trade today.'
                    Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/adr/0025-reference-data-and-market-calendars.md')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Decide the reference data store and the market calendars'
                            Area               = 'Architecture'
                            Tags               = 'ADR-0008; ADR-0014; ADR-0017; ADR-0019'
                            AcceptanceCriteria = 'docs/adr/0025-reference-data-and-market-calendars.md ''Reference data store and market calendars'' is Accepted. It compares a Cosmos DB container per kind of reference data in the database signallog, a separate database, Azure Table Storage, Azure SQL Database on the free tier and files packaged with each app, with cost, the data model for later reference data (products, instruments, market conventions), operations, least privilege and few moving parts, and chooses the container.<br><br>It defines the model: business day calendars with an ID, the weekdays without business, an explicit list of non-business dates, each with a name, a kind (statutory, one-off or exchange closure), a source and the date it was read, and the date through which the list is complete; early closes belong to trading calendars, which are a separate kind; rule kinds for the last trading day in SignalLog.Domain, and products that name their rule kind, its parameters and the IDs of the calendars, including a rule that needs a business day in two calendars. It defines the flow: JSON under contracts/reference with a JSON Schema, changed by pull request, checked in CI (including a test that every calendar covers the next 12 months), loaded after a merge by the infrastructure workflow, whose identity may write the reference containers but no other container, which also removes documents that the files no longer hold; apps read with a role scoped to the container and cache for a day.<br><br>It draws the line to ADR 0019: a halt, a delayed open, a volatility interruption or a price limit is market status, not calendar data. More Information names the later work: the calendar agent, more venues, trading calendars and the revision of ADR 0019. ADR 0008 and ADR 0017 link to the new ADR; new facts cite their sources by key in sources.toml; docs/adr/README.md, the navigation, docs/index.md and docs/note.md list ADR 0025; the strict build of the site and check_references.py pass.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Store the reference data and the UK business day calendar'
                            Area               = 'Platform'
                            Tags               = 'ADR-0008; ADR-0017; ADR-0025'
                            AcceptanceCriteria = 'The environment template creates the container business-calendars in the database signallog, partitioned by /id and indexing nothing, as cosmos-config.json does in the emulator. The identity of the deploy job of iac.yml, named in prod.bicepparam, gets Cosmos DB Built-in Data Contributor scoped to each reference container; the function app of the adapters gets Cosmos DB Built-in Data Reader scoped to business-calendars only, and app settings with the account endpoint and the database.<br><br>contracts/reference/business-calendars/uk-business-days.json lists the bank holidays of England and Wales from 2026-01-01 to 2027-12-31 with their names, kinds, source (GOV.UK) and the date read; contracts/reference/schemas/business-calendar.json is its JSON Schema. BusinessCalendarTests in SignalLog.Contracts.Tests fails when a calendar breaks the schema, is not named by its ID, lists a date twice, out of order, outside its coverage or on a non-business weekday, or covers less than the next 12 months.<br><br>After the template, the deploy job of iac.yml runs eng/azure/Import-ReferenceData.ps1, which upserts every file of contracts/reference into the container of its folder with a Microsoft Entra token of the identity and deletes documents that no file holds; iac.yml also runs on changes to contracts/reference. Start-LocalPlatform.ps1 creates the container and loads the same files into the emulator. Pester tests cover the template, the workflow and the load with a mocked REST API.<br><br>ADR 0025 gets revision 1: the infrastructure workflow loads the reference data (the owner''s decision in the review of PR #104), and a calendar states coversFrom. infra/README.md, eng/local/README.md and contracts/README.md describe the reference data. The publish script checks after the deployment that the container holds uk-business-days.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Replay the current front months of TTF and Brent'
                            Area               = 'Adapters'
                            Tags               = 'ADR-0011; ADR-0014'
                            AcceptanceCriteria = 'SignalLog.Domain implements two rule kinds for the last trading day: n UK business days before the first day of the delivery month (TTF, n = 2) and the last business day of the n-th month before the contract month, one business day earlier if that day is the business day before Christmas Day or New Year''s Day (Brent, n = 2). A business day calendar answers only for the dates it covers and fails outside them. The front month at a moment is the first contract whose last trading day is on or after the date of that moment in the zone of the calendar, Europe/London (ADR 0014, ADR 0025).<br><br>ReplayOptions names products, not instruments: NDEX.TFM and IFEU.BRN, each with its rule, the calendar uk-business-days, base price, range and tick size. ReplaySource prices the front month of each product at the moment of the run; the formula of the price stays as it is, so the price of a contract is the same as before.<br><br>The function app of the adapters reads the calendar from the container business-calendars with its managed identity and keeps it for a day (a setting, 1 day by default). If the calendar is missing or doesn''t cover the date, the run fails and logs why, with no fallback to weekends only.<br><br>Unit tests in SignalLog.Domain.Tests cover both rules with the dates of market-conventions.md, including the Brent move before New Year''s Day, the cache of calendars and the roll of 2026-12-30: at 23:59 London time the front months are NDEX.TFM.2027-01 and IFEU.BRN.2027-02, at 00:00 on 2026-12-31 NDEX.TFM.2027-02 and IFEU.BRN.2027-03. SignalLog.Adapters.Tests reads uk-business-days.json with the serializer of the store and covers the London date in summer and the failures. replay-price-generator.md and market-conventions.md describe the front month; check_references.py passes.<br><br>The publish script checks after the deployment that the latest prices of the Query API hold NDEX.TFM.2027-01 and IFEU.BRN.2027-02 with prices from the last 5 minutes.'
                        }
                    )
                }
                @{
                    Type        = 'Feature'
                    Title       = 'Observability'
                    Area        = 'Platform'
                    Tags        = 'ADR-0007; NFR-OPS-01'
                    Description = 'One trace follows a tick through every hop, with metrics and logs beside it: first on a developer machine, where Aspire starts the whole chain and shows its telemetry, then in prod through OpenTelemetry and Azure Monitor, with alerts and within the daily limit of the logs.'
                    Links       = @('https://github.com/AlexeyGane/signallog/blob/main/docs/adr/0007-observability.md')
                    Children    = @(
                        @{
                            Type               = 'User Story'
                            Title              = 'Run the whole chain locally with Aspire and see the path of a tick'
                            Area               = 'Platform'
                            Tags               = 'ADR-0007; ADR-0016; NFR-OPS-01'
                            AcceptanceCriteria = 'One F5 on the AppHost (eng/local/SignalLog.AppHost) in Visual Studio starts the whole chain and the Aspire dashboard: the function apps on their ports (ingress 7071, adapters 7072, ingestion 7073, api 7074), the web UI on 5173, the Service Bus emulator with the topology of eng/local/servicebus-config.json, and Azurite. The Cosmos DB emulator for Windows is an external resource; the AppHost starts it when needed and creates its database, containers and reference data before the function apps start. Connection strings come from the resources of the AppHost, not from settings that are edited by hand.<br><br>The dashboard shows the path of one tick as one trace: adapter, ingress, Service Bus, ingestion, Cosmos DB.<br><br>OpenTelemetry (traces, metrics, logs) is set up in one shared place and is exported over OTLP only when OTEL_EXPORTER_OTLP_ENDPOINT is set. No direct integration with Application Insights is added.<br><br>Prod does not change: without that variable the function apps register no OpenTelemetry, host.json stays as it is, and a change of the AppHost alone deploys nothing. After the merge the function apps start on prod, Application Insights gets the same kinds and volume of telemetry per tick as before, and there are no exporter errors.<br><br>The future of Start-LocalPlatform.ps1 and LocalConsole is decided with reasons. local.settings.json only gains keys.<br><br>An ADR, Local orchestration with Aspire, records the decision without publishing through Aspire and is listed in docs/adr/README.md; eng/local/README.md says how to run the chain; every new fact cites its source by key.<br><br>Not in this story: tests with Aspire.Hosting.Testing and Aspire in CI.'
                        }
                        @{
                            Type               = 'User Story'
                            Title              = 'Keep the telemetry of the hot path within half of the daily log limit'
                            Area               = 'Platform'
                            Tags               = 'ADR-0007; ADR-0026; NFR-COST-01; NFR-OPS-01'
                            AcceptanceCriteria = 'The volume is measured on prod before the change, read only: KB per tick by kind of record, and the background without ticks (hosts, adapter, Query API with the page open).<br><br>Hot path (adapters, ingress, ingestion): metrics replace the log records of each tick: accepted, stored, refused, and the age of a tick when it is stored. Successful invocations are sampled, and the hosts write Warning and above. Exceptions and dead-letter events are always written and never sampled (ADR 0007).<br><br>The way the metrics leave prod is chosen from Microsoft Learn and the code of AB#107, with the reasons written down. The telemetry mode of the Functions host does not change on prod. The Aspire dashboard shows what it showed after AB#107.<br><br>ADR 0007 gets a revision, and every page that describes the telemetry of prod agrees with it. Whether the ingestion can run with 512 MB instead of 2,048 MB is answered with numbers from prod.<br><br>The .NET packages are back on version 10 while the apps run on .NET 10, and Dependabot does not propose their next major version.<br><br>After the deployment: 60 minutes of live demo at 5 ticks per second (18,000 ticks), background included, take at most half of the daily limit of the logs, 50 MB, calculated from the measured KB per tick; a deliberate error is complete in Application Insights. The tick rate on prod is not raised.<br><br>Not in this story: the OpenTelemetry mode of the Functions host on prod, alerts on dead-letter messages and on the size of the topic, revision 9 of ADR 0016.'
                        }
                    )
                }
            )
        }
    )
}
