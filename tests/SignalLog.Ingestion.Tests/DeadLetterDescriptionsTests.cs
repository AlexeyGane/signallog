using SignalLog.Ingestion.Core;

namespace SignalLog.Ingestion.Tests;

// The dead-letter description stays within the size of a Service Bus message property
public sealed class DeadLetterDescriptionsTests
{
    [Fact]
    public void Short_errors_are_joined_as_they_are()
    {
        string description = DeadLetterDescriptions.Of(["/data/currency: bad", "/data/unit: bad"]);

        Assert.Equal("/data/currency: bad; /data/unit: bad", description);
    }

    [Fact]
    public void A_long_description_is_cut_to_the_limit_with_a_mark()
    {
        string longError = new('x', DeadLetterDescriptions.MaxLength);

        string description = DeadLetterDescriptions.Of(["/data/currency: bad", longError]);

        Assert.Equal(DeadLetterDescriptions.MaxLength, description.Length);
        Assert.EndsWith("...", description, StringComparison.Ordinal);
    }
}
