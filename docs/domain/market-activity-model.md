# Market activity model

How often futures on crude oil and natural gas trade, and how that activity spreads over the day. The [replay price generator](replay-price-generator.md) needs it to send ticks at a believable rate, and the platform needs it to know the load that it must carry. The decision and the load targets are in [ADR 0026](../adr/0026-market-activity-model-and-load-targets.md); the terms of the sources are in [data sources and their terms](../legal/data-sources.md).

The model counts **trades**. Quotes and order book updates are far more frequent and need a multiplier of their own; SignalLog does not model them.

## 1. The model in one formula

```text
rate(instrument, t) = k(instrument) × B × profile(venue, local time) × burst(t)
```

| Term | Meaning | Status |
|---|---|---|
| `B` | Mean rate of the benchmark: 254 trades per second | Measured (section 2) |
| `k` | Activity of the instrument as a share of the benchmark | Computed from open volumes and an assumed trade size (section 3) |
| `profile` | Shape of the day: quiet, active and busy hours, with a mean of 1 over the session | Times from the venues; levels assumed (section 4) |
| `burst` | Short multiplier during a burst, otherwise 1 | Hypothesis (section 5) |

A benchmark makes the numbers comparable: "Brent is about 3 % of Binance spot" stays meaningful when both markets grow, and a load test can be stated as a share of a market that anyone can measure.

## 2. The benchmark: Binance spot

Binance publishes the number of trades of every pair and minute through an API that needs no key,[^binance-market-data-only] trades around the clock, and is very active, so the whole range from a quiet minute to a burst can be measured. **Observed**, 2026-12-14 to 2026-12-21, the 300 most active spot pairs, which made 92 % of all spot trades on the day of the selection:

| Level | Trades per second | Against the mean |
|---|---|---|
| Mean of the week | 254 | 1 |
| Median minute | 218 | 0.9 |
| 99th percentile of the minutes | 798 | 3.1 |
| 99.9th percentile of the minutes | 1,613 | 6.4 |
| Busiest minute (2026-12-20 14:00 UTC) | 4,783 | 19 |
| Busiest second, 60 pairs only (2026-12-20 14:00:22 UTC) | 18,406 | 72 |

*Derived from data of Binance Vision, available under CC BY-NC-SA 4.0.*[^binance-vision-terms]

<a id="what-counts-as-a-trade"></a>
**What counts as one trade.** The benchmark counts single trades: one match between a buyer and a seller. An incoming order that takes liquidity from several waiting orders therefore makes several trades. Some feeds report such an order, called a taker or aggressive order, as fewer records; Binance itself offers both views, and its aggregate trades join the fills of one taker order at the same price.[^binance-rest-market-data] **Observed**, 2026-12-22, in 12 sampled minutes of four pairs: the number of trades in a bar equalled the number of single trades every time, and was 2 to 4 times the number of aggregate trades. A rate from a feed that reports aggregate trades must not be divided by this benchmark without a correction. The load targets do not depend on it: they come from volume and an assumed number of lots per trade (section 3).

It is one week of one exchange. The rates show how uneven a market is, not a constant of nature.

## 3. The coefficient k

The exchanges publish volume in lots, not in trades. The model divides the volume by the length of the session and by an assumed size of a trade.

```text
k = lots per day / lots per trade / session in seconds / 254
```

Volume is the second quarter of 2026: the first half of the year[^fia-2026-q2-webinar] minus the first quarter,[^fia-2026-q1-webinar] over an assumed 62 trading days.

| Contract | Million lots per day | Lots per trade (assumed) | Session | Trades per second, mean | k |
|---|---|---|---|---|---|
| Brent, ICE Futures Europe | 1.29 | 2 | 22 h[^ice-brn] | 8 | 0.03 |
| WTI (`CL`), NYMEX | 0.93 | 2 | 23 h[^cme-cl-specs] | 6 | 0.02 |
| Henry Hub (`NG`), NYMEX | 0.44 | 2 | 23 h[^cme-ng-specs] | 3 | 0.01 |
| Dutch TTF (`TFM`), ICE Endex | 0.35 | 5 | 21 h 10 min[^ice-tfm] | 1 | 0.004 |
| **Four contracts** | | | | **17** | **0.07** |

- **The size of a trade is the weakest input.** For TTF, 5 lots is the minimum size on screen.[^ice-tfm] For the others, 2 lots is an assumption of the author. With 1 lot per trade in those three, the four contracts make 34 trades per second; with 4 lots, 9.
- **The quarter matters.** The first quarter of 2026 had about 1.5 times the volume of the second in Brent and WTI and twice in TTF; the same calculation gives 26 trades per second.
- **All contract months count together,** because FIA reports the volume of the product. A demo that shows only the front month shows less than this.

The generator therefore aims at a mean of 15 to 25 trades per second for the four instruments together.

## 4. The shape of the day

A futures session is long, but trading gathers around the working hours of Europe and the United States and around fixed events. The events come from the venues and from EIA:

| Event | Local time | Affects |
|---|---|---|
| ICE Endex opens for TTF | 00:50 London[^ice-tfm] | TTF |
| Working day starts in Europe | about 08:00 London (**assumed**) | TTF, Brent |
| Working day starts in the United States | about 09:00 New York (**assumed**) | WTI, Henry Hub, Brent |
| EIA Weekly Petroleum Status Report | Wednesday 10:30 New York[^eia-wpsr-schedule] | WTI, Brent |
| EIA Weekly Natural Gas Storage Report | Thursday 10:30 New York[^eia-wngsr-schedule] | Henry Hub |
| Settlement period of WTI and Henry Hub | 14:28 to 14:30 New York[^cme-nymex-energy-settlement] | WTI, Henry Hub |
| Settlement period of Brent | 19:28 to 19:30 London[^ice-settlement-periods] | Brent |
| Daily break on CME Globex | 17:00 to 18:00 New York[^cme-cl-specs] | WTI, Henry Hub |

EIA moves a release in a week with a public holiday.[^eia-wpsr-schedule][^eia-wngsr-schedule]

The profile has three levels. The times follow the events above; the levels are assumptions.

| Level | Hours, London time | Activity |
|---|---|---|
| Quiet | 22:00 to 07:00 | Far below the mean of the session; zero in a break |
| Active | 07:00 to 13:00 and 20:00 to 22:00 | Around the mean |
| Busy | 13:00 to 20:00, when Europe and the United States overlap, and the settlement periods | Up to 3 times the mean, the ratio of the 99th percentile minute of the benchmark |

A busy hour of the four contracts is therefore 40 to 70 trades per second: 3.1 times a mean of 17 is 55.

**Events follow the clock of their venue, not UTC.** The clocks of the United States and the United Kingdom change on different dates, so for a few weeks a year 14:28 in New York is not 19:28 in London ([time and delivery](time-and-delivery.md#2-dst-transitions-used-in-the-examples)). The generator computes each event in the zone of its venue ([ADR 0017](../adr/0017-time-and-timezones.md)).

## 5. Bursts: a hypothesis

Trades come in clusters. In the benchmark the busiest minute has 19 times the mean rate and the busiest second at least 72 times. Applied to 17 trades per second, that is about 330 and 1,250 trades per second.

How strong the bursts of oil and gas futures are was not measured. Until it is, the model assumes a burst of a few seconds at **10 times a busy hour, 400 to 700 trades per second**, which lies between these two values. The number sets the size of a load test; it is not a statement about the market.

## 6. How the parameters were checked

The order of magnitude was checked internally against the sizes that the order page of Databento, a licensed vendor, shows for downloads of ICE and CME trades. No data was ordered, and no number of that check is on this page: the agreement of the vendor does not permit publishing information derived from the data ([data sources and their terms](../legal/data-sources.md#3-databento-internal-calibration-only)).

## 7. Open questions

| Question | Why it matters | Where to look |
|---|---|---|
| How many lots does a trade have on average? | `k` is proportional to its inverse | Licensed trades, with a written approval to publish the result |
| How strong and how long are bursts in oil and gas futures? | Size of the load test and of the peak mode of the demo | Licensed trades around an EIA release and a settlement period |
| How many trading days did each venue have in the quarter? | Volume per day; 62 is an assumption | Trading calendars of ICE and CME Group |
| How far apart are the levels of the profile? | Realism of the generator outside busy hours | Licensed trades per hour |

## See also

- [ADR 0026](../adr/0026-market-activity-model-and-load-targets.md): why this model, the load targets, the two modes of the demo and what they cost.
- [Market conventions](market-conventions.md): sessions and the zones that they are anchored to.

[^binance-market-data-only]: [Binance, Market Data Only URLs](../references/index.md#binance-market-data-only): the operation `klines`; each bar carries its number of trades.
[^binance-rest-market-data]: [Binance, Market Data endpoints](../references/index.md#binance-rest-market-data), Compressed/Aggregate trades list.
[^binance-vision-terms]: [Binance Vision Dataset Terms](../references/index.md#binance-vision-terms), section 4.7.
[^fia-2026-q1-webinar]: [FIA, Q1 2026 ETD Webinar](../references/index.md#fia-2026-q1-webinar), slide 10.
[^fia-2026-q2-webinar]: [FIA, Q2 2026 ETD Webinar](../references/index.md#fia-2026-q2-webinar), slide 10.
[^ice-brn]: [ICE, Brent Crude Futures](../references/index.md#ice-brn), trading hours.
[^ice-tfm]: [ICE, TTF futures on ICE Endex](../references/index.md#ice-tfm), trading hours and minimum trading size.
[^cme-cl-specs]: [CME Group, Crude Oil futures](../references/index.md#cme-cl-specs), trading hours.
[^cme-ng-specs]: [CME Group, Henry Hub Natural Gas futures](../references/index.md#cme-ng-specs), trading hours.
[^cme-nymex-energy-settlement]: [CME Group, NYMEX energy futures daily settlement procedure](../references/index.md#cme-nymex-energy-settlement).
[^ice-settlement-periods]: [ICE, Designated Settlement Periods and Volume Thresholds](../references/index.md#ice-settlement-periods).
[^eia-wpsr-schedule]: [EIA, Weekly Petroleum Status Report schedule](../references/index.md#eia-wpsr-schedule).
[^eia-wngsr-schedule]: [EIA, Weekly Natural Gas Storage Report schedule](../references/index.md#eia-wngsr-schedule).
