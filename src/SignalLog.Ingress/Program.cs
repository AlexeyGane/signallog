using Azure.Messaging.ServiceBus;

using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;

using SignalLog.Contracts;
using SignalLog.Ingress;
using SignalLog.Ingress.Core;
using SignalLog.Messaging;
using SignalLog.Observability;

FunctionsApplicationBuilder builder = FunctionsApplication.CreateBuilder(args);

// Local runs only: the host window is titled with the path of dotnet; the project name tells the windows apart
LocalConsole.SetTitle(typeof(Program).Assembly);

// Under Aspire: traces, metrics and logs over OTLP (ADR 0028); in Azure: the metrics to Azure Monitor (ADR 0007)
builder.AddObservability();

builder.ConfigureFunctionsWebApplication();

// The Service Bus client from its section (AppSettings.ServiceBus): the emulator locally, managed identity in Azure
builder.Services.AddServiceBusClient(builder.Configuration, AppSettings.ServiceBus);

builder.Services.AddSingleton(static s => s.GetRequiredService<ServiceBusClient>().CreateSender(TickMessages.Topic));
builder.Services.AddSingleton<ITickSender, ServiceBusTickSender>();

const string envelopeEncoding = $"{AppSettings.Ingress}__{nameof(EnvelopeOptions.EnvelopeEncoding)}";
const string encodingMessage =
    $"The app setting {envelopeEncoding} must be {ContentEncodings.Gzip} or {ContentEncodings.Identity}.";

builder.Services
    .AddOptions<EnvelopeOptions>()
    .BindConfiguration(AppSettings.Ingress)
    .Validate(static options => options.HasValidEnvelopeEncoding(), encodingMessage)
    .ValidateOnStart();
builder.Services.AddSingleton<TickIngressHandler>();
builder.Services.AddSingleton<IngressMetrics>();

builder.Build().Run();
