using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Api.Core;

/// <summary>
/// Builds the OHLC bars of the newest intervals that have ticks from ticks read newest first. Only intervals with
/// ticks become bars, so a chart has no gaps when the adapters were off and still shows the last
/// <see cref="BarRequest.Limit"/> bars after the demo stops (ADR 0024).
/// </summary>
/// <remarks>
/// The store sorts by venue time only; the open and the close of an interval are decided here by the full order key,
/// the venue time and then the event id (ADR 0008), so ticks with the same time give the same bar in any order.
/// </remarks>
public sealed class BarBuilder
{
    private readonly TimeSpan _length;
    private readonly int _limit;
    private readonly Dictionary<DateTimeOffset, BarAccumulator> _bars = [];
    private DateTimeOffset _oldestStart = DateTimeOffset.MaxValue;

    /// <summary>A builder of at most <paramref name="limit"/> bars of <paramref name="length"/>.</summary>
    public BarBuilder(TimeSpan length, int limit)
    {
        ArgumentOutOfRangeException.ThrowIfLessThanOrEqual(length, TimeSpan.Zero);
        ArgumentOutOfRangeException.ThrowIfLessThan(limit, 1);

        _length = length;
        _limit = limit;
    }

    /// <summary>The number of ticks added.</summary>
    public int TickCount { get; private set; }

    /// <summary>
    /// True when the builder has <see cref="BarRequest.Limit"/> bars. Read after a month of ticks, it means the bars
    /// are complete: a bar of 1, 5 or 15 minutes starts at a whole multiple of its length since midnight, so it never
    /// spans two months, and an older month can only hold older bars.
    /// </summary>
    public bool IsFull => _bars.Count >= _limit;

    /// <summary>
    /// The start of the interval of length <paramref name="length"/> that holds <paramref name="time"/>: a whole
    /// multiple of the length since midnight UTC (ADR 0017).
    /// </summary>
    public static DateTimeOffset GetBarStart(DateTimeOffset time, TimeSpan length)
    {
        long utcTicks = time.UtcTicks;

        return new DateTimeOffset(utcTicks - (utcTicks % length.Ticks), TimeSpan.Zero);
    }

    /// <summary>
    /// Adds <paramref name="tick"/>; false when the builder already has <see cref="BarRequest.Limit"/> bars and the
    /// tick is older than all of them, so every older tick can be skipped: the bars are complete.
    /// </summary>
    public bool TryAdd(StoredTick tick)
    {
        ArgumentNullException.ThrowIfNull(tick);

        DateTimeOffset start = GetBarStart(tick.EventTimeUtc, _length);
        if (!_bars.TryGetValue(start, out BarAccumulator? bar))
        {
            if (_bars.Count == _limit && start < _oldestStart)
            {
                return false;
            }

            bar = new BarAccumulator();
            _bars[start] = bar;
            _oldestStart = start < _oldestStart ? start : _oldestStart;
        }

        bar.Add(tick);
        TickCount++;

        return true;
    }

    /// <summary>
    /// The bars, oldest first. When the ticks stopped before the store ran out of older ones, the oldest interval may
    /// be missing ticks: <paramref name="oldestIsComplete"/> false leaves it out.
    /// </summary>
    public IReadOnlyList<PriceBar> ToBars(bool oldestIsComplete)
    {
        IEnumerable<KeyValuePair<DateTimeOffset, BarAccumulator>> ordered = _bars.OrderBy(static bar => bar.Key);
        if (!oldestIsComplete)
        {
            ordered = ordered.Skip(1);
        }

        // The newest bars when more than the limit were started: a tick of a newer interval can arrive after the
        // limit was reached only if the store did not sort strictly, and then the oldest bars are the ones to drop
        return [.. ordered.TakeLast(_limit).Select(static bar => bar.Value.ToBar(bar.Key))];
    }

    // The running open, high, low and close of one interval
    private sealed class BarAccumulator
    {
        private string _openKey = string.Empty;
        private string _closeKey = string.Empty;
        private decimal _open;
        private decimal _close;
        private decimal _high = decimal.MinValue;
        private decimal _low = decimal.MaxValue;
        private int _count;
        private bool _hasLive;
        private bool _hasReplay;
        private string _currency = string.Empty;
        private string _unit = string.Empty;

        public void Add(StoredTick tick)
        {
            string key = TickOrder.CreateKey(tick.EventTimeUtc, tick.Id);
            if (_count == 0 || string.CompareOrdinal(key, _openKey) < 0)
            {
                _openKey = key;
                _open = tick.Price;
            }

            if (_count == 0 || string.CompareOrdinal(key, _closeKey) > 0)
            {
                // The currency and unit of the close: one instrument has one of each (ADR 0014)
                _closeKey = key;
                _close = tick.Price;
                _currency = tick.Currency;
                _unit = tick.Unit;
            }

            _high = Math.Max(_high, tick.Price);
            _low = Math.Min(_low, tick.Price);
            _hasLive |= tick.SourceKind == SourceKind.Live;
            _hasReplay |= tick.SourceKind == SourceKind.Replay;
            _count++;
        }

        public PriceBar ToBar(DateTimeOffset start)
        {
            List<SourceKind> sourceKinds = [];
            if (_hasLive)
            {
                sourceKinds.Add(SourceKind.Live);
            }

            if (_hasReplay)
            {
                sourceKinds.Add(SourceKind.Replay);
            }

            return new PriceBar
            {
                StartUtc = start,
                Open = _open,
                High = _high,
                Low = _low,
                Close = _close,
                TickCount = _count,
                Currency = _currency,
                Unit = _unit,
                SourceKinds = sourceKinds,
            };
        }
    }
}
