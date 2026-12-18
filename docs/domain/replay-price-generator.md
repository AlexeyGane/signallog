# Replay price generator

How the replay adapter turns a seed, an [instrument](glossary.md#instrument) and a moment in time into a believable last price: why the price is a pure function rather than a random walk, how the random numbers are made without `System.Random`, how cosine interpolation smooths them, how the result is kept inside a band and on the tick grid, and which contract the price belongs to. The decision to use replay as the default source is in [ADR 0011](../adr/0011-market-data-sourcing-and-licensing.md) and on [Market data sources](market-data-sources.md); the code is `ReplaySource` in `src/SignalLog.Adapters.Core`, and the rules that pick the contract are in `src/SignalLog.Domain`. Figures on this page were computed on 2026-11-12 by running that code.

## 1. The problem: a price without memory

The usual way to simulate a price is a **random walk**: each price is the previous one plus a random step.

```text
P(n) = P(n-1) + e(n)        e(n) a random step, for example ±0.07
```

A random walk needs the previous price. The replay adapter cannot keep it:

- `ReplayAdapter` is a timer function on Azure Functions Flex Consumption ([ADR 0006](../adr/0006-compute-hosting.md)). Between runs the app can scale to zero, and the next run may start in a new process on another machine, so nothing held in memory survives.
- Storing the last price outside (a blob, a database) adds infrastructure and a race when two instances run at once.
- Replaying the walk from a fixed start on every run would add up about 450,000 one-minute steps by November 2026, and the result would still depend on the random generator staying the same (section 4).

The generator therefore computes the price as a **pure function**:

```text
price = f(seed, instrument, time)
```

The same arguments always give the same price, on any machine, in any process, with no state. The price at 09:15 is computed directly, without the price at 09:14, yet consecutive minutes still join into a smooth line (section 7).

## 2. The pipeline at a glance

```mermaid
flowchart LR
    T["time t<br/>(UTC, milliseconds)"] --> M["minutes since<br/>2026-01-01 00:00 UTC"]
    M --> H["hourly layer<br/>x = m / 60"]
    M --> D["daily layer<br/>x = m / 1440"]
    S["seed + instrument id"] --> K["key<br/>SplitMix64(seed XOR FNV-1a(id))"]
    K --> H
    K --> D
    H --> N["noise = 0.6 · hourly + 0.4 · daily<br/>in [-1, 1]"]
    D --> N
    N --> P["price = base · (1 + range · noise)"]
    P --> R["round to the tick size<br/>(decimal)"]
```

Each layer is **value noise**: random values fixed at evenly spaced knots, joined by cosine interpolation. The technique comes from procedural graphics, where it draws clouds, terrain and marble.[^perlin-1985]

<a id="knots"></a>
## 3. From time to knots

Time becomes a real number of minutes since a fixed epoch, 2026-01-01 00:00 UTC:

```text
m = (t - 2026-01-01T00:00:00Z) in minutes        about 450,795 at 2026-11-11 09:15
```

Each layer divides `m` by its knot spacing and splits the result into a whole part (the knot to the left) and a fraction (the position between two knots):

```text
hourly layer:  x = m / 60      k = floor(x)    f = x - k      (f from 0 to 1)
daily layer:   x = m / 1440    k = floor(x)    f = x - k
```

At 09:15 the hourly layer is a quarter of the way from the 09:00 knot to the 10:00 knot: `f = 0.25`.

## 4. Random values at the knots

Every knot `k` needs a random value `r(k)` in `[-1, 1)` with three properties:

| Property | Why |
| --- | --- |
| Deterministic | The same key and knot always give the same value, so the price is reproducible |
| Random-looking | Neighbouring knots 7,513 and 7,514 give unrelated values |
| Direct access | The value of knot `k` is computed without generating knots 0 to `k - 1` |

A random number generator such as `System.Random` is a **stream**: the 7,513th value needs the 7,512 before it. The generator uses a **hash function** instead, which mixes its input so thoroughly that the output looks random.

<a id="constants"></a>
The algorithms below use a few fixed constants. They are not tuning values: changing one changes every replayed price. The code writes the 64-bit patterns in hexadecimal, as their sources publish them, so they can be compared with the source digit by digit, and gives the decimal value in a comment.

| Constant | Hexadecimal | Decimal | What it is | Used in |
| --- | --- | --- | --- | --- |
| `GoldenGamma` | 0x9E3779B97F4A7C15 | 11 400 714 819 323 198 485 | 2⁶⁴ / φ₁ rounded down, φ₁ ≈ 1.6180 the golden ratio[^jdk8-splittablerandom-gamma] | SplitMix64 (4.1), knot keys (4.3) |
| `MixMultiplier1` | 0xBF58476D1CE4E5B9 | 13 787 848 793 156 543 929 | First multiplier of Stafford's Mix13 | SplitMix64 (4.1) |
| `MixMultiplier2` | 0x94D049BB133111EB | 10 723 151 780 598 845 931 | Second multiplier of Mix13 | SplitMix64 (4.1) |
| `MixShift1` | — | 30 | First shift of Mix13, in bits | SplitMix64 (4.1) |
| `MixShift2` | — | 27 | Second shift of Mix13, in bits | SplitMix64 (4.1) |
| `MixShift3` | — | 31 | Last shift of Mix13, in bits | SplitMix64 (4.1) |
| `DiscardedBits` | — | 11 | 64 − 53: the low bits a `double` cannot hold | 64 bits to [-1, 1) (4.2) |
| `UnitIntervalStep` | — | 2⁻⁵³ | The step between neighbouring values in [0, 1) | 64 bits to [-1, 1) (4.2) |
| `Fnv1a.OffsetBasis` | 0xCBF29CE484222325 | 14 695 981 039 346 656 037 | Starting value of the 64-bit FNV-1a hash | Instrument key (4.3) |
| `Fnv1a.Prime` | 0x100000001B3 | 1 099 511 628 211 | 64-bit FNV prime, 2⁴⁰ + 2⁸ + 0xB3 | Instrument key (4.3) |
| `DailySalt` | 0xD1B54A32D192ED03 | 15 111 065 706 836 454 659 | 2⁶⁴ / φ₃ rounded down, φ₃ ≈ 1.2207 | Key of the daily layer, so that it does not repeat the hourly layer (4.3) |

Counts of bits are small numbers that no source writes in hexadecimal, so the code and the table give them in decimal. The weights of the two layers, 0.6 and 0.4, are in [section 6](#two-layers).

<a id="generalized-golden-ratios"></a>
**Generalized golden ratios.** φ₁ and φ₃ belong to a family that Martin Roberts uses to build quasirandom sequences, which cover a space as evenly as possible. For a dimension d, φ_d is the only positive root of xᵈ⁺¹ = x + 1. In dimension 1 the equation is x² = x + 1, and its root φ₁ ≈ 1.6180 is the golden ratio. Roberts writes that the Dutch architect and Benedictine monk Hans van der Laan called the family *harmonious numbers* in 1928. Van der Laan discovered φ₂ that year as the base of his system of architectural proportions and called it the *plastic number*.[^padovan-2002] In one dimension Roberts places the n-th point at the fractional part of s + n·α, and α = 1/φ gives the lowest discrepancy; in d dimensions α has the components 1/φ_d, 1/φ_d², …, 1/φ_dᵈ.[^roberts-2018-family] The first three members:

| d | Equation | φ_d | 2⁶⁴ / φ_d, rounded down |
| --- | --- | --- | --- |
| 1 | x² = x + 1 | φ₁ ≈ 1.6180, the golden ratio | 0x9E3779B97F4A7C15 (`GoldenGamma`) |
| 2 | x³ = x + 1 | φ₂ ≈ 1.3247, the plastic constant | 0xC13FA9A902A6328F (not used) |
| 3 | x⁴ = x + 1 | φ₃ ≈ 1.2207 | 0xD1B54A32D192ED03 (`DailySalt`) |

The generator uses none of the geometry: it takes only the bits of the scaled number, which are odd and have no regular pattern, so they bring no correlation of their own. As d grows, φ_d approaches 1, because the root of xᵈ⁺¹ = x + 1 gets closer to 1. The last column was computed for this page.

<a id="mix13"></a>
**Shifts and multipliers of Mix13.** Austin Appleby's MurmurHash3 finalizer mixes 64 bits with "two multiplies, three shifts and three exclusive-ors"; he chose its five numbers with simulated annealing driven by random inputs. David Stafford kept the structure and searched again, this time with low-entropy inputs such as counting numbers, because real keys look like that. He published the 14 best mixers as Mix01 to Mix14;[^stafford-2011-search] on his low-entropy keys Mix13 has the lowest maximum and mean error of the 14. Java's `SplittableRandom` adopted it as "Stafford variant 13",[^jdk8-splittablerandom] and SplitMix64 is known with it since. No single number has a meaning of its own: the five together are the combination that won the search. What every such combination needs is that the multipliers are odd, so each multiplication can be reversed (4.1), and that the shifts are close to half of the 64 bits, so each round brings the high half down into the low half.

<a id="fnv-constants"></a>
**FNV-1a constants.** The 64-bit FNV prime is the smallest prime p of the form 2⁴⁰ + 2⁸ + b with three conditions: 0 < b < 2⁸, b has four or five one bits, and p mod (2⁴⁰ − 2²⁴ − 1) > 2²⁴ + 2⁸ + 2⁷. Such primes "tend to have better dispersion properties". For 64 bits b = 0xB3, with five one bits.[^rfc-9923-prime] For 64 bits the third condition is simpler than it looks: p is larger than the modulus, so the remainder is p − (2⁴⁰ − 2²⁴ − 1) = 2²⁴ + 2⁸ + 1 + b, and the condition becomes b ≥ 128, the top bit of b set. Of the eight b below 2⁸ that make p prime, four have four or five one bits (0x2F, 0x57, 0xB3, 0xC3), and two of these are at least 128; 0xB3 is the smaller. These counts were computed for this page. The offset basis is the 64-bit FNV-0 hash, that is FNV-1 started from 0, of the ASCII string `chongo <Landon Curt Noll> /\../\`; the RFC notes that almost any offset basis would do as long as it is not zero.[^rfc-9923-basis]

<a id="splitmix64"></a>
### 4.1 SplitMix64

SplitMix64 is the generator by Steele, Lea and Flood;[^steele-2014] the code uses its step as Java's `SplittableRandom` implements it.[^jdk8-splittablerandom] It takes a 64-bit value, adds a constant and mixes the bits with the finalizer that David Stafford published as Mix13:[^stafford-2011]

```text
z = x + GoldenGamma
z = (z XOR (z >> MixShift1)) · MixMultiplier1
z = (z XOR (z >> MixShift2)) · MixMultiplier2
return z XOR (z >> MixShift3)
```

All arithmetic is modulo 2⁶⁴: the bits above the 64th are dropped, which in C# is `unchecked` `ulong` arithmetic. Two properties matter:

- **Every step is a bijection.** Adding a constant is reversible; multiplying by an odd constant is reversible modulo 2⁶⁴ (an odd number has a multiplicative inverse); `z XOR (z >> s)` is reversible, because the top `s` bits are unchanged and reveal the next ones. So the function permutes all 2⁶⁴ values and never maps two inputs to one output.
- **Avalanche.** Shifts with XOR move high bits into low bits, multiplications move low bits into high bits. After three rounds, flipping one input bit flips about half of the output bits, so knots 7,513 and 7,514, which differ in one bit, produce unrelated values.

<a id="uniform"></a>
### 4.2 From 64 bits to a value in [-1, 1)

```text
u = (bits >> 11) · 2⁻⁵³        53 high bits → a double in [0, 1)
r = 2u - 1                      → [-1, 1)
```

A `double` has a 53-bit significand, so every one of the 2⁵³ values is represented exactly and all are equally likely. The shift by 11 = 64 - 53 keeps the high bits; `SplittableRandom` computes its `nextDouble` the same way, with the step 2⁻⁵³.[^jdk8-splittablerandom-double]

<a id="instrument-key"></a>
### 4.3 A key per instrument and seed

If TTF and Brent shared one noise, their lines would move in step. Each instrument therefore has its own key:

```text
key = SplitMix64(seed XOR FNV-1a(instrumentId))
r(k) = SplitMix64(key XOR (k · GoldenGamma))     mapped to [-1, 1) as in 4.2
```

**FNV-1a** (Fowler–Noll–Vo) XORs each input byte into the hash and multiplies by the FNV prime.[^rfc-9923] The generator uses the 64-bit offset basis and prime, but feeds the instrument id one UTF-16 code unit at a time instead of one byte; instrument ids are ASCII ([ADR 0014](../adr/0014-instrument-domain-model.md)), so this is a stable, deterministic variant, not the byte-exact FNV-1a value:

```text
h = 0xCBF29CE484222325                  offset basis
for each character c:  h = (h XOR c) · 0x100000001B3     modulo 2⁶⁴
```

The **seed** (default 20261111) selects a whole family of paths: another seed gives other prices for the same instruments and times. The daily layer XORs the key with a constant ("salt") so that its knots do not reuse the hourly values. The salt is 0xD1B54A32D192ED03: 2⁶⁴ divided by φ₃ ≈ 1.2207, rounded down. Like the golden gamma, the number is odd and its bits have no regular pattern. Any such constant would do; this one only has to differ from the hourly key, and it can be derived and explained rather than picked at random.

### 4.4 Why not System.Random or string.GetHashCode

- `new Random(seed)` is a stream (no direct access), and its sequence for a seed is not promised to stay the same: Microsoft's documentation notes that the same seed "may produce different sequences of random numbers if run on different versions of .NET".[^ms-dotnet-random] A runtime upgrade could then change every replayed price without a change in SignalLog.
- `string.GetHashCode()` is randomized per process in .NET: "two subsequent runs of the same program may return different hash codes".[^ms-dotnet-string-gethashcode] Each function run would get another key, and the price would jump to a random place in the band every minute. FNV-1a, written out in the code, gives the same 64 bits everywhere.

<a id="cosine-interpolation"></a>
## 5. Cosine interpolation

Between two knots the layer moves from value `a` to value `b`. **Linear interpolation**, `a + (b - a) · f`, joins the knots with straight segments and makes a corner at each knot: the price would change direction exactly on the hour.

**Cosine interpolation** replaces the fraction `f` with a smooth weight:[^bourke-1999]

```text
w(f) = (1 - cos(π · f)) / 2
value = a + (b - a) · w(f)
```

| f | cos(π·f) | w(f) |
| --- | --- | --- |
| 0 | 1 | 0 |
| 0.25 | 0.7071 | 0.1464 |
| 0.5 | 0 | 0.5 |
| 0.75 | -0.7071 | 0.8536 |
| 1 | -1 | 1 |

`w` starts and ends with zero slope, so the curve arrives at a knot and leaves it without a corner. Example at 09:15 with `a = 0.2` at 09:00 and `b = -0.6` at 10:00: `0.2 + (-0.8) · 0.1464 = 0.0829`.

The chart joins the same five knot values (0.2, -0.6, 0.9, 0.1, -0.4) both ways: the grey linear line turns sharply at each knot, the blue cosine line rounds every turn.

```mermaid
%%{init: {"themeVariables": {"xyChart": {"plotColorPalette": "#9ca3af, #2563eb"}}}}%%
xychart-beta
    title "Linear and cosine interpolation between the same knots"
    x-axis "knot position" 0 --> 4
    y-axis "value" -1 --> 1
    line [0.2, 0.12, 0.04, -0.04, -0.12, -0.2, -0.28, -0.36, -0.44, -0.52, -0.6, -0.45, -0.3, -0.15, -0, 0.15, 0.3, 0.45, 0.6, 0.75, 0.9, 0.82, 0.74, 0.66, 0.58, 0.5, 0.42, 0.34, 0.26, 0.18, 0.1, 0.05, -0, -0.05, -0.1, -0.15, -0.2, -0.25, -0.3, -0.35, -0.4]
    line [0.2, 0.18, 0.124, 0.035, -0.076, -0.2, -0.324, -0.435, -0.524, -0.58, -0.6, -0.563, -0.457, -0.291, -0.082, 0.15, 0.382, 0.591, 0.757, 0.863, 0.9, 0.88, 0.824, 0.735, 0.624, 0.5, 0.376, 0.265, 0.176, 0.12, 0.1, 0.088, 0.052, -0.003, -0.073, -0.15, -0.227, -0.297, -0.352, -0.388, -0.4]
```

Cosine interpolation keeps the curve smooth at the knots, but not its second derivative; smoother schemes (cubic, Perlin's quintic fade) exist and are not needed for a price display.

<a id="two-layers"></a>
## 6. Two layers

One hourly layer gives waves an hour long. A second, daily layer adds a slow drift, so that some days trade higher and some lower:

```text
noise = 0.6 · hourly(m / 60) + 0.4 · daily(m / 1440)
```

Each layer lies in `[-1, 1]` and the weights add up to 1, so the noise also lies in `[-1, 1]`.

## 7. From noise to a price

```text
price = base · (1 + range · noise)
final = round(price / tick) · tick         round half to even, in decimal
```

The defaults (`ReplayOptions`) sit near the market of November 2026. They belong to a product; the instrument is its front month (section 7.1), which on 2026-11-11 was `NDEX.TFM.2026-12` for TTF and `IFEU.BRN.2027-01` for Brent:

| Product | Base | Range | Band | Tick size |
| --- | --- | --- | --- | --- |
| TTF `NDEX.TFM` | 85 EUR/MWh | ±8 % | 78.20 – 91.80 EUR/MWh | 0.005 EUR/MWh |
| Brent `IFEU.BRN` | 91 USD/bbl | ±6 % | 85.54 – 96.46 USD/bbl | 0.01 USD/bbl |

Example: a raw TTF price of 82.7263 EUR/MWh divided by the tick of 0.005 EUR/MWh is 16,545.26 ticks, rounded to 16,545 ticks, times 0.005 EUR/MWh is **82.725 EUR/MWh**. The arithmetic is in `decimal`, as [ADR 0012](../adr/0012-message-contract-and-versioning.md) requires for prices; only the noise itself is a `double`.

Three days of TTF at one sample every 20 minutes, from 2026-11-11 00:00 UTC (the adapter runs every minute):

```mermaid
%%{init: {"themeVariables": {"xyChart": {"plotColorPalette": "#2563eb"}}}}%%
xychart-beta
    title "TTF NDEX.TFM.2026-12, seed 20261111, 2026-11-11 to 2026-11-14"
    x-axis "hours from 2026-11-11 00:00 UTC" 0 --> 72
    y-axis "EUR/MWh" 78 --> 92
    line [83.555, 83.37, 83.005, 82.825, 82.625, 82.215, 82.02, 81.91, 81.665, 81.56, 82.84, 85.38, 86.665, 86.37, 85.75, 85.465, 84.645, 82.975, 82.165, 82.6, 83.42, 83.855, 84.47, 85.65, 86.27, 85.225, 83.09, 82.05, 83.175, 85.37, 86.495, 86.2, 85.54, 85.24, 86.365, 88.55, 89.675, 88.85, 87.13, 86.3, 87.28, 89.175, 90.15, 88.955, 86.505, 85.305, 84.86, 83.9, 83.445, 83.545, 83.68, 83.775, 85.58, 89.135, 90.935, 89.195, 85.67, 83.925, 83.96, 83.995, 84.025, 85.495, 88.395, 89.855, 88.865, 86.855, 85.855, 86.215, 86.905, 87.255, 86.545, 85.12, 84.405, 84.965, 86.08, 86.635, 86.395, 85.925, 85.68, 86.99, 89.63, 90.93, 89.52, 86.73, 85.31, 85.895, 87.12, 87.695, 87.645, 87.6, 87.54, 86.845, 85.525, 84.82, 85.055, 85.6, 85.83, 86.4, 87.635, 88.205, 87.96, 87.57, 87.325, 86.825, 85.93, 85.43, 84.64, 83.175, 82.385, 82.15, 81.78, 81.545, 81.4, 81.22, 81.08, 82.03, 84.03, 84.98, 84.24, 82.85, 82.115, 83.47, 86.28, 87.64, 86.155, 83.265, 81.785, 81.73, 81.695, 81.645, 82.11, 83.1, 83.57, 83.84, 84.425, 84.7, 83.56, 81.32, 80.19, 80.265, 80.445, 80.53, 80.495, 80.44, 80.415, 81.11, 82.5, 83.195, 83.95, 85.45, 86.205, 84.48, 81.02, 79.295, 80.69, 83.475, 84.87, 85.06, 85.445, 85.64, 85.695, 85.8, 85.86, 84.805, 82.685, 81.63, 82.77, 85.045, 86.185, 85.545, 84.25, 83.61, 84.295, 85.66, 86.345, 86.465, 86.685, 86.805, 84.89, 81.055, 79.14, 79.135, 79.115, 79.115, 79.385, 79.92, 80.19, 80.16, 80.085, 80.05, 80.475, 81.3, 81.725, 81.765, 81.84, 81.885, 82.77, 84.54, 85.425, 84.91, 83.865, 83.35, 82.86, 81.88, 81.395, 81.86, 82.79, 83.26, 82.945, 82.31, 81.995, 82.44, 83.32, 83.765, 83.435, 82.78, 82.45]
```

Over these three days, one price per minute (4,321 prices per instrument):

| Instrument | Lowest | Highest | Distinct prices | Largest one-minute step |
| --- | --- | --- | --- | --- |
| TTF | 79.110 EUR/MWh | 90.935 EUR/MWh | 1,683 | 0.205 EUR/MWh |
| Brent | 86.49 USD/bbl | 94.85 USD/bbl | 785 | 0.16 USD/bbl |

<a id="front-month"></a>
### 7.1 Which contract: the front month

Each run prices the [front month](glossary.md#front-month) of each product at the moment of the run. `ReplayOptions` names, for each product, the calendar and the [last trading day](glossary.md#last-trading-day) rule ([market conventions](market-conventions.md#last-trading-day-rules)):

| Product | Rule in `SignalLog.Domain` | Calendar |
| --- | --- | --- |
| TTF `NDEX.TFM` | `BusinessDaysBeforeDeliveryRule`, 2 business days before the first day of the delivery month | `uk-business-days` |
| Brent `IFEU.BRN` | `LastBusinessDayBeforeContractMonthRule`, last business day of the 2nd month before the contract month, one business day earlier before Christmas Day or New Year's Day | `uk-business-days` |

1. The source reads the calendar from the Cosmos DB container `business-calendars` and keeps it for one day (`CalendarCacheDuration`, default 1 day), as [ADR 0025](../adr/0025-reference-data-and-market-calendars.md) decides.
2. The trading date is the date of the moment in the zone of the calendar, Europe/London.
3. The front month is the first contract whose last trading day is on or after the trading date. A contract stays the front month until midnight London time at the end of its last trading day.

If the calendar is missing, or the trading date is outside the dates that the calendar covers, the run fails and logs why; it doesn't fall back to weekends only.

Example, the roll of 2026-12-30: that day is the last trading day of both `NDEX.TFM.2027-01` and `IFEU.BRN.2027-02`. For Brent the last business day of December 2026 is 31 December, the business day before New Year's Day, so the rule moves it one business day earlier.

| Time in London | TTF | Brent |
| --- | --- | --- |
| 2026-12-30 23:59 | `NDEX.TFM.2027-01` | `IFEU.BRN.2027-02` |
| 2026-12-31 00:00 | `NDEX.TFM.2027-02` | `IFEU.BRN.2027-03` |

The price is a function of the instrument ID (section 4.3), so at a roll the line of each product continues from another level, as the price of a new contract does.

## 8. How large can one minute's step be

The steepest part of a cosine segment is its middle, where the slope of `w` is π/2 per knot interval. Between knots of -1 and +1 the layer changes by at most

```text
(π / 2) · 2 per knot interval
hourly layer:  π / 60 ≈ 0.052 per minute      weighted 0.6  → 0.031
daily layer:   π / 1440 ≈ 0.0022 per minute   weighted 0.4  → 0.0009
noise:         at most ≈ 0.032 per minute
```

For TTF that bounds a one-minute step at `85 · 0.08 · 0.032 ≈ 0.22` EUR/MWh, plus up to one tick from rounding; the largest observed step is 0.205 EUR/MWh. The test `Consecutive_minutes_move_by_small_steps` allows 10 % of the band per minute (0.68 EUR/MWh for TTF), well above the bound.

## 9. What the tests guarantee

| Property | Test in `tests/SignalLog.Adapters.Tests` |
| --- | --- |
| The same seed and time give the same ticks in another instance | `Same_seed_and_time_give_the_same_ticks_in_another_instance` |
| Another seed gives other prices | `Another_seed_gives_other_prices` |
| Prices stay in the band, on the tick grid, and move between runs | `Prices_stay_in_the_band_on_the_tick_grid_and_move_between_runs` |
| Consecutive minutes move by small steps | `Consecutive_minutes_move_by_small_steps` |
| Ticks are REPLAY LAST prices at the current millisecond | `Ticks_are_replay_last_prices_of_every_instrument_at_the_current_millisecond` |
| The events of a run validate against the v1 schema | `Publishes_one_event_per_instrument_that_validates_against_the_v1_schema` |
| The front months roll at midnight in London | `The_front_months_roll_at_midnight_in_london` |
| The trading date is the date in London in summer too | `The_trading_date_is_the_date_in_london_in_summer_too` |
| Without the calendar, or outside its coverage, the run fails | `Without_the_calendar_the_run_fails`, `On_a_date_the_calendar_does_not_cover_the_run_fails` |

The last trading day rules, the front month and the cache of calendars have their own unit tests in `tests/SignalLog.Domain.Tests`.

## 10. Limits

The generator draws a believable line, not a model of the market:

- The price never leaves its band and always drifts back towards the base; real prices trend and break out.
- There are no jumps (Brent fell more than 8 % on one day in early November 2026), no fat tails and no changes in volatility.
- There are no trading sessions or outages, and prices move on weekends and holidays too, so the alerting rules of [ADR 0017](../adr/0017-time-and-timezones.md) cannot be exercised yet. The calendar only decides which contract trades.
- Only the front month is priced; there is no curve of later months.

The next replay stories address these: [reference data](glossary.md#reference-data) for instruments, calibration from public statistics ([market data sources](market-data-sources.md), section 2), sessions and injected faults. They can replace the formula without touching anything else, because it sits behind `IMarketDataSource`.

## See also

- Code: `ReplaySource` and `ReplayOptions` in [src/SignalLog.Adapters.Core](https://github.com/AlexeyGane/signallog/tree/main/src/SignalLog.Adapters.Core), the rules and the front month in [src/SignalLog.Domain](https://github.com/AlexeyGane/signallog/tree/main/src/SignalLog.Domain); tests in [tests/SignalLog.Adapters.Tests](https://github.com/AlexeyGane/signallog/tree/main/tests/SignalLog.Adapters.Tests) and [tests/SignalLog.Domain.Tests](https://github.com/AlexeyGane/signallog/tree/main/tests/SignalLog.Domain.Tests).
- [ADR 0025](../adr/0025-reference-data-and-market-calendars.md): the reference data and the business day calendars.
- [ADR 0011](../adr/0011-market-data-sourcing-and-licensing.md) and [Market data sources](market-data-sources.md): why replay is the default source.

[^perlin-1985]: [Perlin 1985](../references/index.md#perlin-1985): procedural noise from random values at lattice points joined by smooth interpolation.
[^steele-2014]: [Steele, Lea, Flood 2014](../references/index.md#steele-2014): the SplitMix generator.
[^jdk8-splittablerandom]: [SplittableRandom, JDK 8](../references/index.md#jdk8-splittablerandom): `mix64`, "Stafford variant 13".
[^stafford-2011]: [Stafford 2011](../references/index.md#stafford-2011): the table of mixers, Mix13 (shifts 30, 27, 31; multipliers 0xBF58476D1CE4E5B9 and 0x94D049BB133111EB).
[^padovan-2002]: [Padovan 2002](../references/index.md#padovan-2002), abstract: the plastic number, discovered by van der Laan in 1928.
[^stafford-2011-search]: [Stafford 2011](../references/index.md#stafford-2011): the search on low-entropy inputs and the table of error results for Mix01 to Mix14.
[^rfc-9923-prime]: [RFC 9923](../references/index.md#rfc-9923), section 2.1, table 1.
[^rfc-9923-basis]: [RFC 9923](../references/index.md#rfc-9923), section 2.2, table 2.
[^jdk8-splittablerandom-gamma]: [SplittableRandom, JDK 8](../references/index.md#jdk8-splittablerandom): `GOLDEN_GAMMA = 0x9e3779b97f4a7c15`, "the golden ratio scaled to 64bits".
[^jdk8-splittablerandom-double]: [SplittableRandom, JDK 8](../references/index.md#jdk8-splittablerandom): `nextDouble` and `DOUBLE_UNIT = 0x1.0p-53`.
[^roberts-2018-family]: [Roberts 2018](../references/index.md#roberts-2018): the definitions of φ_d and of the R_d sequence; φ₂ ≈ 1.324717957244746, "often called the plastic constant", φ₃ ≈ 1.22074408460575947536.
[^bourke-1999]: [Bourke 1999](../references/index.md#bourke-1999), cosine interpolation: `mu2 = (1-cos(mu*PI))/2`.
[^rfc-9923]: [RFC 9923](../references/index.md#rfc-9923), section 2 (FNV-1a) and section 5, tables 1 and 2 (64-bit FNV prime 0x100000001B3 and offset basis 0xCBF29CE484222325).
[^ms-dotnet-random]: [Random class](../references/index.md#ms-dotnet-random), the passage on generating the same sequence from a seed.
[^ms-dotnet-string-gethashcode]: [String.GetHashCode](../references/index.md#ms-dotnet-string-gethashcode), Remarks.
