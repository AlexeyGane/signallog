namespace SignalLog.Ingress.Core;

/// <summary>A tick that passed the contract check: the attributes the message needs and the body as received.</summary>
/// <param name="Id">The CloudEvents <c>id</c>, a UUIDv7; becomes the Service Bus <c>MessageId</c> (ADR 0009).</param>
/// <param name="Type">The CloudEvents <c>type</c>, for example <c>signallog.price.tick.v1</c>.</param>
/// <param name="TraceParent">The W3C <c>traceparent</c> of the producing operation.</param>
/// <param name="Body">The request body, byte for byte, so that unknown fields reach the consumers (ADR 0012).</param>
public sealed record AcceptedTick(string Id, string Type, string TraceParent, ReadOnlyMemory<byte> Body);
