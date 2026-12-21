using SignalLog.Store;

namespace SignalLog.Api.Tests;

// The state of the live demo in memory, with an ETag that changes on every write as in Cosmos DB; a test can make the
// next writes lose the race to another write
internal sealed class FakeDemoStateStore : IDemoStateStore
{
    private int _version;

    public DemoStateDocument? State { get; private set; }

    public int Writes { get; private set; }

    public int LostWrites { get; set; }

    public void Seed(DemoStateDocument state)
    {
        State = state;
        _version++;
    }

    public Task<DemoStateRead> ReadAsync(CancellationToken cancellationToken)
    {
        string? eTag = State is null ? null : ETag();
        return Task.FromResult(new DemoStateRead(State, eTag));
    }

    public Task<bool> TryWriteAsync(DemoStateDocument state, string? eTag, CancellationToken cancellationToken)
    {
        if (LostWrites > 0)
        {
            LostWrites--;
            return Task.FromResult(false);
        }

        bool matches = eTag is null ? State is null : State is not null && eTag == ETag();
        if (matches)
        {
            State = state;
            _version++;
            Writes++;
        }

        return Task.FromResult(matches);
    }

    private string ETag()
    {
        return $"\"{_version}\"";
    }
}
