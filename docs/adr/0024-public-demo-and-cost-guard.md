# 0024 — Public demo, fault injection and cost guard

| Field | Value |
|---|---|
| Status | Accepted 2026-12-16 (revision 8) |
| Date | 2026-12-16 (revision 1: 2026-12-19 and 2026-12-20; revisions 2 and 3: 2026-12-22; revision 4: 2026-12-23; revision 5: 2026-12-25; revision 6: 2026-12-26; revision 7: 2026-12-27; revision 8: 2026-12-31) |
| Deciders | Solution Architect, Key Developer *(both roles held by one person — see README)* |
| Supersedes | [0005](0005-identity-and-access.md) in part: the human users and the role `SignalLog.Viewer`; [0015](0015-ui-and-real-time-push.md) in part: driver D3 (sign-in with Viewer and Admin) |
| Related | [0000](0000-cost-optimization-strategy.md), [0006](0006-compute-hosting.md), [0009](0009-event-driven-ingestion.md), [0010](0010-api-management-ingestion-gateway.md), [0013](0013-adapter-control-plane.md), [0016](0016-environments-and-infrastructure-as-code.md), [0018](0018-latency-and-freshness-targets.md), [0026](0026-market-activity-model-and-load-targets.md) |
| Traces to | NFR-COST-01 (monthly run cost), NFR-SEC-02 (least privilege), C4 L2: Web UI, Query API; Azure Boards Feature "Public demo" |

**Revision 1** (2026-12-19 and 2026-12-20, AB#97): the owner chose, for the story "Start live demo", that a chain of scheduled Service Bus messages runs the replay adapter instead of a timer that turns its app setting on and off; that everyone with the same source of access shares one lease; that the quota of the bare link is 30 minutes per day until the invite codes come; that the page polls the latest prices and not the bars; that the idle time is 5 minutes, a setting of the API that the status tells the web UI, so that an unattended tab costs at most 8 minutes; and that the numbers of the demo and its kill switch are app settings until the Admin sign-in. The sections *Live demo lease*, *Quotas*, *Platform limits* and *State* say how.

**Revision 2** (2026-12-22, AB#100): the owner chose that the page has no Refresh button and updates by itself while the demo runs: it reads the latest prices every 5 seconds, and once more after the demo has stopped. The bullet *Polling* in *Platform limits* says how.

**Revision 3** (2026-12-22, AB#103): the owner chose that a visitor who starts the live demo picks one of two modes, *realistic load* or *peak*. The bullet *Mode* in *Live demo lease* says how; the rates, their caps and their cost are in [0026](0026-market-activity-model-and-load-targets.md#demo-modes). Until a story builds the choice, the demo runs as before.

**Revision 4** (2026-12-23, AB#104): the owner chose that the page compares two to four instruments on one chart, as lines in percent of change, and that the Query API has a third operation for it, the bars of several instruments. The bullet *Polling* in *Platform limits* says when the page reads them.

**Revision 5** (2026-12-25, AB#110): the owner chose that a visitor sees prices that change every few seconds. The demo sends 5 ticks per second, each at the time of its event, from one run that lasts for the whole slot, and the page reads the latest prices every 2 seconds. The ingestion moves to instances of 512 MB. The bullets *Run and stop* and *Ticks of a slot* in *Live demo lease*, *Polling* in *Platform limits* and the section *Cost* say how; [Numbers of the live demo](#demo-numbers) lists every number with its setting and its reason.

**Revision 6** (2026-12-26, AB#110): after the first run at 5 ticks per second on `prod`, the owner chose one instance for the ingestion instead of up to ten, and the whole global cap of 60 minutes per day for the bare link, which is the only source of access today. The global cap doesn't change, so neither does the bound on the cost. [First run](#first-run) has the measurements and [One instance for the ingestion](#ingestion-instances) the reason.

**Revision 7** (2026-12-27, AB#108): the owner chose that a visitor who is not an engineer can follow the demo: the page counts down to the first new price, says that the demo runs only when that price has arrived, and keeps an event log of what it sees. The countdown and the log make no request of their own. The change in percent of a price counts from the first new price of the demo on the page, because the generator has no trading sessions. [Numbers of the live demo](#demo-numbers) lists the new numbers, and [Waits of a visitor](#visitor-waits) the measurements behind them.

**Revision 8** (2026-12-31, AB#112): ticks travel in envelopes now ([0026](0026-market-activity-model-and-load-targets.md#packing-as-built)), so this page names the limits of the code again: up to 80 ticks per second instead of 10, and `Demo__MaxInFlight` counts envelopes instead of ticks. The rate on `prod` stays at 5 ticks per second. Measurements and estimates from before packing keep their numbers and are marked. For AB#108 the page also repeats its first read by itself: the gateway gives up a call to the API after 20 seconds, so the longer timeout of the page from revision 7 is not enough when the API starts slowly.

## Context and Problem Statement

SignalLog is a portfolio project ([0022](0022-web-ui-framework.md)). On 2026-12-16 the owner decided to send the link to the web UI with his CV. A potential employer opens it once, without an account, and should see more than a table of prices: how the system behaves when a function fails, a price provider goes silent or invalid messages arrive, which is what the platform is built to handle.

Two earlier decisions stand in the way. [0005](0005-identity-and-access.md) and [0015](0015-ui-and-real-time-push.md) sign every person in with Microsoft Entra ID and give them the role `SignalLog.Viewer` or `SignalLog.Admin`; a visitor from a CV has neither an account in the directory nor a role. And the replay adapter is off by default ([0010](0010-api-management-ingestion-gateway.md)), because every tick it sends costs executions, messages and telemetry: a demo that runs all month would break the budget of [0000](0000-cost-optimization-strategy.md).

The question is: **how can anyone with the link watch live prices and trigger failures, while the system stays safe and its cost stays within the budget?**

## Decision Drivers

- D1 — Open to anyone with the link: no account, no sign-in, no invitation; the visitor starts the demo and the failures himself.
- D2 — Cost: the base set of the environment plus the demo stays within the USD 20 budget ([0000](0000-cost-optimization-strategy.md)); what costs money stops when nobody watches.
- D3 — Safety: an anonymous visitor can't change real resources, send data of his own into the pipeline or spend more than a fixed quota.
- D4 — Fidelity: a failure goes through the real paths of the platform (dead-letter queue, duplicate detection, staleness), not through an animation in the browser.
- D5 — Platform limits: API Management Consumption, Azure SignalR Service Free and Static Web Apps Free, which the environment already uses.

## Considered Options

1. **Public demo on demand:** anonymous reads, a lease that starts the replay adapter for a while, quotas of demo minutes per source of access, and failures emulated by flags that the functions read.
2. **Sign-in for every visitor:** each visitor gets an account or a guest invitation and the role Viewer, as [0005](0005-identity-and-access.md) planned.
3. **Always-on demo:** the replay adapter runs all month; the failures are shown by the web UI only.
4. **Recorded demo:** a video and screenshots of the system working and failing, linked from the CV.

## Decision Outcome

**Chosen option:** Option 1, because it is the only one that lets a visitor without an account drive the real system (D1, D4) while every minute of it is capped (D2, D3).

### Access

| Who | How they are recognized | What they can do |
|---|---|---|
| Visitor | Not at all: anonymous | Read the prices and the Query API; start the live demo; run a fault scenario from the catalog |
| Holder of an invite code | The code in the link, sent as a header; not an identity | The same as a visitor, from the quota of the code |
| Admin | Entra ID sign-in (OIDC, authorization code with PKCE) with the app role `SignalLog.Admin` | Control the real adapters ([0013](0013-adapter-control-plane.md)); turn the demo off; create and disable invite codes; change the quotas |
| Function apps, gateway, pipelines | Managed identities and workload identity federation, as in [0005](0005-identity-and-access.md) | Unchanged |

The role `SignalLog.Viewer` is dropped: nothing in SignalLog is for signed-in readers only. Sign-in becomes the owner's tool, so it comes after the stories that a visitor needs.

<a id="lease-limits"></a>
### Live demo lease

A lease is a record of the state ([State](#state)) with its source, its start, its expiry and the minutes charged to it. Three limits bound it:

| Limit | First value | Enforced by | Meaning |
|---|---|---|---|
| Heartbeat window | 3 minutes | Server | The lease expires this long after the last heartbeat: a hidden or closed tab stops the demo within minutes |
| Idle time | 15 minutes; 5 minutes (revision 1) | Browser, with the value from the server (revision 1) | A visible tab whose visitor hasn't moved the pointer, typed, scrolled or touched the page for this long stops sending heartbeats and offers to resume |
| Lease length | 60 minutes | Server | A lease never runs longer, whatever the heartbeats; then the visitor starts a new one, from the same quota |

- **Start.** "Start live demo" takes a lease. While a lease is active, the replay adapter and the generators of the scenarios run; the first lease switches them on. Everyone who comes through the same source of access shares its lease (revision 1): a visitor who starts the demo while it runs joins it, so the tabs of one browser, and two visitors with the same link, charge the quota once.
- **Mode** (revision 3). The visitor who starts the demo chooses *realistic load* or *peak*, and the lease records it. A visitor who joins sees the running mode. Both modes spend the same quota of minutes. The peak mode is offered only once ticks travel packed ([0026](0026-market-activity-model-and-load-targets.md#packing)). It differs from the scenario *Burst*: the mode sets the load of a whole lease, the scenario adds one bounded burst to it.
- **Heartbeat.** Once a minute, and at once when the tab becomes visible again, the web UI sends a heartbeat, but only while the Page Visibility API reports the document as `visible` and the visitor isn't idle. A hidden tab (in the background, in a minimized window, behind a locked screen) sends nothing. A window covered by another window usually still counts as visible; the idle time covers that case. The tabs of one browser share one lease, so a second tab doesn't charge the quota twice. When the page goes away, the UI releases the lease with a beacon; delivery isn't guaranteed, so the heartbeat window remains the rule.
- **Server checks.** The browser's checks only save money; a script can send heartbeats forever. On every heartbeat the server checks that the lease exists, isn't released and hasn't reached its length, and that neither the quota of its source nor the global cap is spent; it then sets the expiry to the end of the heartbeat window, but not past the length of the lease, and charges the minutes that have passed. The write is conditional on the ETag of the record, so two heartbeats at once charge once.
- **Run and stop** (revision 1). No timer runs while nobody watches. The replay adapter of the demo is a function on the Service Bus queue `replay-demo`: each message runs it once and, while the lease lasts, schedules the message of the next slot of 10 seconds, the schedule of the replay. The message ID names the slot, and duplicate detection of the queue[^ms-service-bus-duplicate-detection] keeps one message per slot, so the API can schedule the next slot on every start and heartbeat: that starts the chain within seconds and restarts it if it breaks off. When the lease has ended, the next message finds it so and schedules nothing: the chain stops within one slot. Starting the demo writes no app setting, so no anonymous endpoint needs a role on Azure Resource Manager and no app restarts; the timer of the replay adapter stays disabled for the owner's test windows ([0013](0013-adapter-control-plane.md)).
- **Ticks of a slot** (revision 5). A run lasts for its slot of 10 seconds, takes each tick at the time of its event and sends it in an envelope, which leaves up to 250 ms after its first tick (revision 8). The rate is the app setting `Demo__TicksPerSecond` of the function app adapters, 5 for all instruments together; the code refuses more than 80, the mean of the peak mode ([0026](0026-market-activity-model-and-load-targets.md#demo-modes)). Up to 4 envelopes may wait for their answer at once (`Demo__MaxInFlight`), so a slow answer of the gateway does not slow the demo down. A run knows the end of the lease and sends nothing after it. The kill switch restarts the app; a run that the host cancels stops between two ticks and loses at most the envelope that it has not sent yet, and if the platform lets a run finish first, it ends with its slot, at most 10 seconds later. Messages that waited or were delivered again share the ticks of the slot with the run that is under way, so they don't raise the rate, and a tick that is more than 2 seconds late (`Demo__MaxLateness`) is left out. The owner chose this over sending the ticks of a slot at once, which costs a tenth of the time of the adapters but moves the prices only every 10 seconds, and over slots of 2 seconds, which cost the same as this and need five times the messages.
- **Paid in advance.** A start or a heartbeat moves the end of the lease and charges the time by which it moves it, never more than is left of the quotas. The demo therefore stops when the quota is spent, even if heartbeats go on, and nothing is charged after the last heartbeat.
- **Kill switch.** The Admin can turn the demo off at once, and so can the budget: a budget at subscription scope can call an action group when a threshold is met[^ms-cost-budgets-tutorial], which calls the same switch. A budget on its own only notifies; it doesn't stop spending[^ms-startup-cost-baseline], so the quotas below, not the budget, keep the cost in bounds. Until the Admin sign-in, the switch is the app setting `Demo__Enabled` of the function apps api and adapters, which `eng/azure/Set-LiveDemo.ps1` sets; the next deployment turns the demo on again (revision 1).

<a id="quotas"></a>
### Quotas

Every source of access has its own quota of demo minutes. A source whose quota is spent gets HTTP 403 with the time it is available again; it does **not** fall back to the quota of the bare link, so one busy channel can't use up what is left for everyone else.

| Source | Created by | Quota (first values) | Valid |
|---|---|---|---|
| Invite code for one CV | The Admin, per application | 30 minutes per day, at most 180 in all | 30 days |
| Channel code (LinkedIn, a cover letter template) | The Admin, per channel | 30 minutes per day, shared by everyone who came through it | Until disabled |
| Bare link, no code | Always there | 60 minutes per day, shared: the whole global cap, as it is the only source today (revision 6; 30 minutes before, revision 1). With the invite codes it goes down to 15 | Always |
| **Global cap** | Over all sources | **60 minutes per day** of the demo running | Always |

- **Counting.** A source pays for the minutes of its own leases. The global cap counts the minutes during which the demo runs, whoever holds the leases, because that is what costs money. A day is a UTC day.
- **Settings.** Every number of the demo is a setting that the Admin changes without a deployment. Until the Admin sign-in, they are app settings of the function app api (`Demo__*`), which the owner changes with the Azure CLI; a change restarts the app (revision 1). The settings are: the three limits of a lease, the idle time among them (revision 1), the quota of the bare link, the default quotas of new codes, the global cap, and the cooldown and hourly limit of the scenarios. The settings live with the state and are read with a short cache; a code can override the defaults of its kind. The values in this ADR are the first ones. The global cap follows from the budget (*Cost*) and is raised only together with it.
- **Remaining time.** The web UI shows the minutes left to its source ("18 minutes left on this link"), so a visitor plans a presentation instead of meeting HTTP 403 in the middle of it.
- **More time.** A code for one CV whose quota is spent offers a button "I need more time". Each press grants more minutes at once, within limits: 15 minutes per press, at most 2 presses per day and 6 in all per code. Channel codes and the bare link have no such button: many people see them, and an automatic grant would remove their only limit. Every press is recorded with the code and its label; to the owner it means that someone wants to show the demo to others. A holder can't reset a quota: a reset that anyone with the link can repeat makes the quota mean nothing, and a code can travel far beyond its first reader.
- **Codes.** A code is 128 random bits. Only its hash is stored, next to a label that the owner chooses ("Acme, CV 2026-12", "LinkedIn"), the quota, the expiry and the minutes used. The web UI reads the code from the link once, keeps it in session storage and removes it from the address bar. A code grants nothing but starting the demo; the Admin disables a leaked one. The labels let the owner see which applications led to a visit.
- **No captcha.** Codes and quotas already bound what a bot can do: without a code it can spend at most the quota of the bare link per day, never the quota of a code. While that quota is the whole global cap (revision 6), one visitor or a bot can use up the demo for the day, but not cost more than the cap. A captcha would add a third-party dependency for little gain (author's assessment); it is reconsidered if the usage records show abuse.

<a id="demo-numbers"></a>
### Numbers of the live demo

Every number that shapes the ticks and the reads of the page (revision 5), where it is set and why it has its value. The numbers of the leases and quotas are in the tables above.

| Number | Value | Set by | Why this value |
|---|---|---|---|
| Ticks per second, all instruments together | 5 | `Demo__TicksPerSecond`, adapters | The owner's choice: with two instruments each price gets a tick every 0.4 seconds, and the cost stays in the budget (*Cost*) |
| Highest rate that the setting accepts | 80 | Constant `MaxTicksPerSecond` | The mean of the peak mode ([0026](0026-market-activity-model-and-load-targets.md#demo-modes)), possible since ticks travel packed. It guards the setting, so it isn't one. `prod` stays at 5 |
| Slot, the length of one run | 10 seconds | `Demo__SlotLength`, api and adapters, the same value | The schedule of the replay since its first version (`ReplayAdapterSchedule`). Not calculated: a compromise between the three effects below |
| Longest slot that the setting accepts | 1 minute | Constant `MaxSlotLength` | The lock of a message on the queue. The host renews the lock of a longer run[^ms-functions-service-bus-trigger], but the demo doesn't need to depend on that |
| Envelopes that wait for their answer at once | 4 | `Demo__MaxInFlight`, adapters | At most one envelope leaves every 250 ms (`Demo__EnvelopeInterval`), so 4 in flight hold the rate while an answer takes up to 1 second, whatever the rate of ticks. An assumption: the answers of the gateway in Azure are not measured yet |
| Lateness after which a tick is left out | 2 seconds | `Demo__MaxLateness`, adapters | The p95 of [NFR-PERF-02](../requirements/nfr.md#nfr-perf-02) for the age of a stored tick: an older one would miss the target before it is sent |
| Instances of the ingestion, at most | 1 | `maximumInstanceCount` of the module `ingestion`, `main.bicep` | One is enough at 5 ticks per second, and more cost more ([One instance for the ingestion](#ingestion-instances)) |
| Read of the latest prices | every 2 seconds | `VITE_PRICE_POLL_SECONDS`, web UI | The visitor sees a change within seconds. Every read bills at least 1,000 ms (*Cost*), so reading every second would cost twice as much and show little more |
| Heartbeat | every 60 seconds | `VITE_HEARTBEAT_SECONDS`, web UI | The heartbeat window is 3 minutes, so a lease survives one lost heartbeat |
| Last read after the end of the demo | after 10 seconds | `VITE_LAST_READ_DELAY_SECONDS`, web UI | No tick is sent after the end of the lease, and a tick is stored within 10 seconds even with cold starts (p99 of [NFR-PERF-02](../requirements/nfr.md#nfr-perf-02)) |
| Countdown when the page opens | from 35 seconds | `VITE_FIRST_ANSWER_SECONDS`, web UI | After idle time the first answer took 14 seconds in one visit, 28 in another and more than 30 in a third ([Waits of a visitor](#visitor-waits)), rounded up to the next 5 seconds. A warm answer arrives within 1 second and the countdown does not appear |
| Time after which the page gives up a read of the Query API | 60 seconds | `VITE_READ_TIMEOUT_SECONDS`, web UI | Until revision 7 it was 30 seconds, and a visitor got an error while the prices were on their way. Twice that time is an allowance: only two such starts have been measured in the browser. A read that hangs in the middle of the demo stops the prices for as long |
| Tries of the first read, of the prices and of the status of the demo | 3 | `VITE_FIRST_READ_ATTEMPTS`, web UI | The gateway waits 20 seconds for the API (`forward-request` in `query-policy.xml` and `demo-policy.xml`), and a start took more than 30. Three tries and two pauses cover more than 60 seconds. Only HTTP 429 (too many requests)[^rfc-6585], HTTP 5xx (server error)[^rfc-9110] and a missing answer are repeated, and only until the page has its first prices |
| Pause before the first read is repeated | 2 to 4 seconds, random | `VITE_FIRST_READ_PAUSE_SECONDS`, web UI | An assumption. The random part keeps visitors who were refused together from coming back together: the gateway lets 10 reads and 5 calls of the demo through at a time |
| Countdown after "Start live demo" | from 35 seconds | `VITE_FIRST_PRICE_SECONDS`, web UI | Two cold starts took 29 and 33 seconds, rounded up to the next 5 seconds. After a warm start the price arrives earlier and the countdown disappears |
| Wait before the page shows that it waits for its first answer | 1 second | `VITE_WAIT_NOTICE_SECONDS`, web UI | A warm answer takes less than 1 second, so the page does not flicker. The owner's choice |
| Time without an answer or a new price after which the event log says so | 8 seconds | `VITE_PAUSE_NOTICE_SECONDS`, web UI | Above the longest delay of a tick in the second run, 5.1 seconds, and below the shortest stall that a visitor saw, 9 seconds |
| Lines of the event log | 6 | `VITE_LOG_LINES`, web UI | The owner asked for 5 to 7: a start and two incidents fit, and the table stays in view |

**Slot.** The length of a slot changes neither the ticks nor their prices: a tick has the same number, time and price in a slot of any length. It changes how often the function starts:

| Slot | Messages per hour of the demo, each with a read of the lease | Wait for the first tick after "Start live demo", without the cold start | Longest time that a run goes on after the kill switch, if the platform lets it finish |
|---|---|---|---|
| 2 seconds | 1,800 | up to 2 seconds | up to 2 seconds |
| 5 seconds | 720 | up to 5 seconds | up to 5 seconds |
| **10 seconds** | **360** | **up to 10 seconds** | **up to 10 seconds** |
| 60 seconds | 60 | up to 60 seconds | up to 60 seconds |

The wait is there because a start schedules the next slot, not the current one. The cost hardly depends on the slot, because the function runs for the whole demo either way. In the first run on `prod` the visitor saw the first tick 33 seconds after a cold start and 4 seconds after a warm one ([First run](#first-run)). The cold start is most of the wait, so a shorter slot would help little, and the slot stays at 10 seconds.

**Not a setting.** The amplitudes and the knots of the fast noise are constants in the code, because they are part of the algorithm: another value gives other prices for the same seed, instrument and time ([Replay price generator](../domain/replay-price-generator.md#fast-layers)). The slot is a setting, because it doesn't.

The settings of the function apps are in `infra/environment/main.bicep`. A change with the Azure CLI restarts the app and lasts until the next deployment. While `Demo__SlotLength` differs between the two apps, both schedule slots of their own and the queue gets more messages than it needs; the ticks don't double, because each has a number that is sent once. The numbers of the web UI are in `src/SignalLog.Web/.env`: Vite puts them into the code of the site when it builds it[^vite-env], so a change needs a deployment of the site.

Within a run up to `Demo__MaxInFlight` envelopes are sent at once, on threads of the pool[^ms-parallel-foreachasync]. What they share, the count of sent ticks and the number of the last tick, changes only by atomic operations[^ms-interlocked]; a plain `count++` is a load, an addition and a store, and two threads that load the same value lose one tick from the count.

### Fault scenarios

The failures of SignalLog are central, not per user: a failing function fails for everyone. So the scenarios are shared: everyone on the site sees the one that is running, in a banner with its name and its end.

- **Emulated, never real.** A scenario sets a flag with an expiry that the functions read, with a cache of a few seconds, and act on: "the ingestion fails for 2 minutes", "the replay adapter is silent for 3 minutes". The flag ends by itself, so a scenario can't leave the system broken. No scenario stops, scales or reconfigures an Azure resource; only the Admin controls the real adapters ([0013](0013-adapter-control-plane.md)).
- **Bounded.** One scenario at a time, a cooldown after each, a limit per hour, and only while the live demo runs. A visitor picks a scenario by name; every parameter comes from the catalog on the server.
- **End now.** Anyone on the site can end the running scenario early. It only turns a flag off, which moves the system towards normal and costs less; the cooldown before the next scenario still applies.
- **Start over.** What the visitor sees of the demo (rejected ticks, dead-lettered messages, dropped duplicates, late ticks, the list of scenario runs, the latency) is a count of events with their times, not a counter kept on the server. "Start over" stores the current time in the browser's session storage, and the web UI shows only what happened since then; a switch shows all of it. A presentation starts from zero for the one who gives it and changes nothing for anyone else. There is no reset on the server: the state is shared, and an anonymous action that deletes data would undo what others are showing.
- **Marked.** Data that a scenario makes is marked as demo data, so that it can be told apart from replayed prices and cleaned up. The mark is decided with the first scenario, within the compatibility rules of [0012](0012-message-contract-and-versioning.md).

The catalog starts with:

| Scenario | What happens | What the visitor sees |
|---|---|---|
| Invalid tick at the gateway | A generator posts ticks that break the schema through API Management | HTTP 400 at the edge; nothing enters the topic ([0010](0010-api-management-ingestion-gateway.md)) |
| Poison message | A generator publishes a malformed message straight to the topic, as a faulty component inside the boundary would | The ingestion dead-letters it with the schema errors ([0009](0009-event-driven-ingestion.md)) |
| Ingestion fails | The ingestion throws for a short time | Retries, a growing backlog, recovery when the flag ends; messages over the delivery limit go to the dead-letter queue |
| Silent adapter | The replay adapter sends nothing for a few minutes | Prices age and turn stale ([0018](0018-latency-and-freshness-targets.md)), then recover |
| Duplicate tick | A tick is sent twice | Duplicate detection and the idempotent write keep one copy |
| Out-of-order and late tick | An older tick arrives after a newer one | The history keeps it; the latest price stays the newer one |
| Burst | A bounded number of ticks in a short time | Latency and scale-out, within the caps |

### Platform limits

- **API Management Consumption** has `rate-limit`, `quota` and `limit-concurrency`, but not `rate-limit-by-key` or `quota-by-key`[^ms-apim-policy-reference]. Limits per source of access therefore live in the functions, with the state below; API Management keeps CORS for the origin of the site and `limit-concurrency` on the demo endpoints.
- **Azure SignalR Service Free** allows 20 concurrent connections and 20,000 messages per unit per day, with no messages beyond that[^ms-azure-service-limits-signalr]. Only outbound messages count, one per receiving client of a broadcast[^ms-signalr-messages-connections]: a tick pushed at once to every open tab would spend the day's messages within an hour. The UI therefore gets one batched snapshot of the changed prices every one to two seconds, at most 3,600 messages per tab and hour, and falls back to polling the Query API when push isn't available.
- **Polling.** When the demo is off, prices don't change, so the UI loads them once and doesn't poll. While the demo runs, it polls only from a visible tab, every 2 seconds (revision 5; 5 seconds before), and it reads the prices once more 10 seconds after the demo has stopped, so the page ends with the last ones (revision 2). Every request is an execution of a function app, so an open tab must not cost anything while nobody looks at it. The poll reads the latest prices only: the page puts the price of the selected instrument into its newest bar and reads the bars again when a new bar starts and for another instrument or bar length, since a read of bars reads ticks from Cosmos DB (revision 1). A comparison follows the same rule for all its lines at once: when a new bar starts, one request reads only the bars since the one before the newest bar read, and the ticks of older bars are not read again (revision 4). After a failed read the page keeps the data that it has: the next poll makes the read again, and while the demo doesn't run, the visitor does so with "Try again" (revision 2).

### State

Leases, quotas, invite codes, grants of more time, settings, flags and the events of the demo live in a container of the Cosmos DB database, inside its free throughput ([0008](0008-data-storage.md)). The first story keeps the lease of the bare link and the counts of the day in one document of the container `demo`, so a start or a heartbeat changes them in one write that is conditional on its ETag; the document expires 2 days after its last write (revision 1). Leases, flags and events carry a time to live (events: 24 hours): an expired item no longer appears in queries, and a background task deletes it with leftover throughput[^ms-cosmos-ttl]. The functions still compare the expiry with the clock, so the end of a flag doesn't depend on when the deletion runs. A timer removes the messages that scenarios sent to the dead-letter queue a few minutes after the scenario ends, so that visitors see them first; it removes only messages marked as demo data. A dead-lettered message without the mark is a real incident for the Admin and is never removed automatically.

### Cost

On demand, Flex Consumption bills the memory of an instance while it executes functions, with a minimum billable execution period of 1,000 ms, plus the number of executions[^ms-flex-consumption-plan]. A subscription gets 100,000 GB-s and 250,000 executions per month free[^azure-functions-pricing]. The estimate uses the rates of the Learn examples, USD 0.000026 per GB-s and USD 0.40 per million executions[^ms-functions-consumption-costs], and an upper bound: during the demo each of the three apps on the path keeps one instance busy for the whole time.

| Instance memory | GB-s per demo hour | 30 hours a month (the global cap) | Cost after the free grant |
|---|---|---|---|
| 2,048 MB for adapters, ingress and ingestion (today) | 21,600 | 648,000 | about USD 14 |
| 512 MB for adapters and ingress, 2,048 MB for ingestion | 10,800 | 324,000 | about USD 6 |
| 512 MB for all three | 5,400 | 162,000 | about USD 2 |

The first version of the demo published 12 ticks a minute, so the bound was far above what it used. At 5 ticks per second (revision 5) the bound is what the demo uses: the run of the adapters lasts for the whole slot, and the ingress and the ingestion are busy most of the time. A tab that reads the prices every 2 seconds adds up to 27,000 GB-s in 30 hours, because an execution is billed for at least 1,000 ms: about USD 0.70 a month after the free grant. All functions together then cost about USD 7 a month with 2,048 MB for the ingestion and about USD 3 with 512 MB, with one busy instance per app. *Estimated before packing:* at 5 ticks per second and two executions per tick, with the reads of one tab, 30 hours make about 1.15 million executions, about USD 0.36 after the free grant and part of the totals above. Since packing the executions follow the envelopes and not the ticks: the run of 2026-12-29 sent 3,851 ticks in 1,920 envelopes ([0026, Measured on prod](0026-market-activity-model-and-load-targets.md#packing-as-built)). Cosmos DB stays in its free tier, and the daily cap of the logs bounds the telemetry ([0007](0007-observability.md)). The base set of the environment costs about USD 10–11 a month ([0000](0000-cost-optimization-strategy.md)), which leaves about USD 9 for the demo:

- **Memory.** The function apps adapters and ingress move to instances of 512 MB with 0.25 cores; the size can be changed at any time[^ms-flex-consumption-plan]. Both do little work per tick. The size is a parameter per app. The ingestion followed with revision 5, after its working set was measured ([0026](0026-market-activity-model-and-load-targets.md#cost)); the first run at 5 ticks per second fits 512 MB ([First run](#first-run)). [Back to 2,048 MB](#ingestion-memory) says when and how the owner changes it back.
- **Budget.** The budget stays USD 20. The global cap of 60 minutes per day (at most about 30 hours a month) fits it with the sizes above; a larger cap comes with a larger budget.
- **Check.** After the first week of the demo, the owner compares the estimate with the meters of the function apps and adjusts the cap.

<a id="first-run"></a>
**First run** at 5 ticks per second on `prod`, 2026-12-26, 16:25 to 16:47 UTC, about 20 minutes of demo in two leases, one open tab, after the deployment of revision 5. Source: Application Insights and the metrics of Azure Monitor; the waits come from the requests of the page, one measurement each. *Measured before packing, one tick per message; the run with envelopes is in [0026, Measured on prod](0026-market-activity-model-and-load-targets.md#packing-as-built).*

| Measured | Value |
|---|---|
| Failed executions, exceptions | None |
| First new price on the page after the start | 33 seconds cold, 4 seconds warm |
| `PersistTick`, warm | About 60 ms at the median, about 130 ms at p95 |
| Age of a stored tick, warm | About 0.06 seconds on average; [NFR-PERF-02](../requirements/nfr.md#nfr-perf-02) allows 2 seconds at p95 |
| Working set of the ingestion | Up to 618 MB of 784 MB, on a level after the first minutes |
| Instances of the ingestion | Mostly 2 or 3, up to 5 |
| Telemetry | About 7 MB, so about 21 MB for 60 minutes; the daily cap is 100 MB |
| Request units | About 19 RU per tick: 7 in `price-ticks` and 12 in `latest-prices`, the reads of the page included |

Two pauses reached the page. Prices stood still for about 14 seconds when the ingestion scaled out to 5 instances, probably because the new ones took ticks before they had started. And the platform replaced the only instance of the adapters twice, which left out the ticks of 11 to 20 seconds each time; why it did so is not known. The kill switch and the bill were not checked in this run.

<a id="visitor-waits"></a>
**Waits of a visitor** (revision 7), measured on `prod`:

| Wait | Measured | Source |
|---|---|---|
| First answer after idle time, in the browser | 28.4 seconds on 2026-12-29 at 20:56 UTC, for the prices and for the status of the demo alike | The page on `prod`, 24 minutes after the last request. One measurement |
| First answer after idle time, in the browser, with the timeout of 60 seconds | 14.2 seconds on 2026-12-31 at 22:24 UTC, for the prices and for the status of the demo alike | The page on `prod`, 30 minutes after the last request. One measurement |
| First answer after idle time that the page gave up | More than 30 seconds | The page on `prod`, 2026-12-29 at 20:16 UTC. Application Insights: the function then ran for 2.0 seconds and answered HTTP 200, so nearly the whole wait was the start of the instance |
| First read after more than 10 minutes without a request | 21 reads: 19 took 1.6 to 2.2 seconds, one 6.3 and one 6.8 seconds | Application Insights, requests of the function app api, 2026-12-21 to 2026-12-27. The duration of the function: the start of an instance before it is not in it, so these numbers say little about the wait of a visitor |
| First new price after a cold start | 33 and 29 seconds | The page, 2026-12-26 and 2026-12-27, one measurement each |
| First new price after a warm start | 4 seconds | The page, 2026-12-26 |
| Slow reads of the prices in the first 80 seconds | 9 and 11 seconds, with HTTP 200 | The page, 2026-12-27. The cause is not known |
| Pauses of the prices when the platform replaced the instance of the adapters | 11 to 20 seconds, twice | The run of 2026-12-26, above |
| Longest delay of a tick in the second run | 5.1 seconds | The run of 2026-12-27, when the platform replaced the instance of the ingestion |

<a id="ingestion-instances"></a>
**One instance for the ingestion** (revision 6). `maximumInstanceCount` of the module `ingestion` is 1, the lowest value that the plan allows[^ms-functions-event-driven-scaling]; it was 10. Reasons:

- **It is enough.** 5 ticks per second at 60 ms each keep less than one execution running at a time, and an instance takes up to 16 messages at once[^ms-functions-target-based-scaling]. How many ticks per second one instance of 512 MB can store is not measured.
- **The estimate holds.** Each further busy instance adds up to USD 1.40 a month at the global cap (54,000 GB-s). With the 3 instances of the first run the bound was about USD 6 and not USD 3.
- **Prices don't wait for new instances.**

The extra instances probably come from the rights of the app: it may only receive, and without the right *Manage* the platform can't read the length of the queue and scales step by step[^ms-functions-target-based-scaling]. *Manage* would also let the app change the namespace, so it isn't granted.

The price: when the platform replaces the instance, ticks wait in the subscription until the new one has started; none is lost. A higher rate, a load test or packing ([0026](0026-market-activity-model-and-load-targets.md#packing)) needs a new measurement and probably a higher limit.

<a id="ingestion-memory"></a>
**Back to 2,048 MB.** Nothing switches the memory of the ingestion by itself: Flex Consumption adds and removes instances, but never changes their size. The owner decides and switches by hand:

- **When.** Any of these: the working set comes close to the 784 MB that an instance of 512 MB offers with the share of the platform; the log shows out-of-memory errors or restarts; the subscription `persist` keeps growing while the demo runs; or the p95 of the age of a stored tick stays above the 2 seconds of [NFR-PERF-02](../requirements/nfr.md#nfr-perf-02).
- **For good.** Set `instanceMemoryMB` of the module `ingestion` in `main.bicep` to 2048 and merge the pull request; the deployment changes the size after its approval.
- **At once.** In the Azure portal, in the function app: **Settings** > **Scale and concurrency** > **Instance memory**; or `az functionapp scale config set --resource-group <group> --name <app> --instance-memory 2048`[^ms-flex-deployment-settings]. The next deployment returns the value of the template, so the pull request has to follow.

The risks of staying at 512 MB: a quarter of a core and less memory can make a write slower or end an instance. No tick is lost by that: a message whose processing fails is delivered again, up to 10 times and then to the dead-letter queue, and the write is idempotent; but prices reach the page later. The risk of 2,048 MB is only the cost: about USD 7 instead of USD 3 a month at the global cap, still inside the budget. The change restarts the app; messages wait in the subscription meanwhile.

### Consequences

- Good, because a visitor from a CV drives the real system with one click, and the failures he triggers exercise the dead-letter queue, duplicate detection and staleness that the platform is built around.
- Good, because the cost is bounded by quotas in code, not by an alert after the fact.
- Good, because the codes show which applications led to a visit.
- Bad, because the API gets anonymous endpoints that change state (leases, scenarios), which need their own limits and tests.
- Bad, because a scenario started by one visitor disturbs everyone else on the site for its duration; the banner and the cooldown make that visible and short.
- Bad, because quotas per source are code of our own, since the gateway on Consumption can't count by key.
- Neutral, because sign-in moves later: it guards only the owner's tools.

Follow-up work, as stories of the Feature "Public demo", in this order:

1. Show everyone what the adapters send: a public Query API with the latest prices and OHLC bars per instrument, computed from `price-ticks`, through API Management; a function app `api` of 512 MB with a managed identity that reads Cosmos DB; CORS for the site only. The web UI shows the prices with their age and a bar chart per instrument with Lightweight Charts ([0022](0022-web-ui-framework.md)). Until story 2 the owner turns the replay adapter on by hand.
2. "Start live demo": the lease, the quota of the bare link, the global cap, the chain of messages that runs the replay adapter (revision 1), the kill switch; instance memory of 512 MB for adapters and ingress. From here the link can go out with a CV.
3. Invite codes: per CV and per channel, the script that creates them, the minutes left on screen, the button for more time, the usage records.
4. Admin sign-in with Microsoft Entra ID, for the kill switch, the codes and the quotas.
5. Batched push through Azure SignalR Service.
6. The fault scenarios, one story each.

### Confirmation

- Without a code, the demo runs no more than the quota of the bare link per day; a test of the lease function covers the quotas, the HTTP 403 of a spent source and the global cap.
- The replay adapter is off within minutes after the last lease ends; the monthly cost review of [0000](0000-cost-optimization-strategy.md) shows the demo as its own line.
- No anonymous endpoint writes to Azure Resource Manager; a review of the roles of the function apps confirms it.
- Review trigger: the demo cost exceeds its share of the budget two months in a row, or the usage records show abuse.

## Pros and Cons of the Options

### Public demo on demand
- Good, because a visitor needs nothing but the link.
- Good, because cost and abuse are bounded by quotas.
- Bad, because it adds anonymous endpoints that change state, and the code that limits them.

### Sign-in for every visitor
- Good, because every action is tied to a person, and [0005](0005-identity-and-access.md) stays as it is.
- Bad, because a recruiter would have to accept an invitation and sign in before seeing anything (D1).
- Bad, because the owner would give a role to every visitor by hand.

### Always-on demo
- Good, because there is nothing to start: the prices are always live.
- Bad, because the replay adapter and the whole path run every hour of the month, about 730 hours instead of a capped 30 (D2).
- Bad, because failures shown only in the browser prove nothing about the platform (D4).

### Recorded demo
- Good, because it costs nothing and can't be abused.
- Bad, because the visitor watches instead of driving, and the recording ages with every change (D1, D4).

## More Information

- [0016](0016-environments-and-infrastructure-as-code.md), revision 6, kept the site public until the sign-in; with this ADR it stays public by design.
- [0013](0013-adapter-control-plane.md) is unchanged: a visitor emulates an outage of an adapter through a flag, and only the Admin stops and starts the real ones.
- The decisions were taken by the owner on 2026-12-16: more time by a button, granted at once within limits; the minutes left on screen; start over in the browser only; the first story shows the ticks and a bar chart per instrument; shared scenarios, a lease that ends 3 minutes after the last heartbeat, after 15 minutes of idle time or after 60 minutes, every number a setting, codes per CV and per channel, a small quota for the bare link, no captcha, the budget of USD 20.

[^ms-cost-budgets-tutorial]: [Microsoft Learn, Tutorial: Create and manage budgets](../references/index.md#ms-cost-budgets-tutorial), section Trigger an action group.
[^ms-startup-cost-baseline]: [Microsoft Learn, Cost baseline for startups](../references/index.md#ms-startup-cost-baseline), section Set budgets per environment, team, and product.
[^ms-service-bus-duplicate-detection]: [Microsoft Learn, Azure Service Bus duplicate message detection](../references/index.md#ms-service-bus-duplicate-detection).
[^ms-apim-policy-reference]: [Microsoft Learn, Azure API Management policy reference](../references/index.md#ms-apim-policy-reference), section Rate limiting and quotas.
[^ms-azure-service-limits-signalr]: [Microsoft Learn, Azure subscription and service limits, quotas, and constraints](../references/index.md#ms-azure-service-limits-signalr), section Azure SignalR Service limits.
[^ms-signalr-messages-connections]: [Microsoft Learn, Messages and connections in Azure SignalR Service](../references/index.md#ms-signalr-messages-connections), section How messages are counted for billing.
[^ms-cosmos-ttl]: [Microsoft Learn, Time to live in Azure Cosmos DB](../references/index.md#ms-cosmos-ttl).
[^ms-functions-service-bus-trigger]: [Microsoft Learn, Azure Service Bus trigger for Azure Functions](../references/index.md#ms-functions-service-bus-trigger), section PeekLock behavior.
[^vite-env]: [Vite, Env Variables and Modes](../references/index.md#vite-env).
[^ms-parallel-foreachasync]: [Microsoft Learn, Parallel.ForEachAsync](../references/index.md#ms-parallel-foreachasync).
[^ms-interlocked]: [Microsoft Learn, Interlocked Class](../references/index.md#ms-interlocked), section Remarks.
[^ms-functions-event-driven-scaling]: [Microsoft Learn, Event-driven scaling in Azure Functions](../references/index.md#ms-functions-event-driven-scaling), section Limit scale-out.
[^ms-functions-target-based-scaling]: [Microsoft Learn, Target-based scaling](../references/index.md#ms-functions-target-based-scaling), sections Service Bus queues and topics and Customizing target-based scaling.
[^ms-flex-deployment-settings]: [Microsoft Learn, Create and manage function apps in the Flex Consumption plan](../references/index.md#ms-flex-deployment-settings), section Configure instance memory.
[^ms-flex-consumption-plan]: [Microsoft Learn, Azure Functions Flex Consumption plan hosting](../references/index.md#ms-flex-consumption-plan), sections Instance sizes and Billing.
[^azure-functions-pricing]: [Microsoft Azure, Azure Functions pricing](../references/index.md#azure-functions-pricing), section Flex Consumption.
[^ms-functions-consumption-costs]: [Microsoft Learn, Estimating consumption-based costs](../references/index.md#ms-functions-consumption-costs), section Consumption-based costs.
[^rfc-6585]: [RFC 6585, Additional HTTP Status Codes](../references/index.md#rfc-6585), section 4.
[^rfc-9110]: [RFC 9110, HTTP Semantics](../references/index.md#rfc-9110), section 15.6.
