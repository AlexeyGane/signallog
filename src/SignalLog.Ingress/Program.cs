using Azure.Identity;
using Azure.Messaging.ServiceBus;

using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.Azure;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;

using SignalLog.Ingress;
using SignalLog.Ingress.Core;
using SignalLog.Observability;

FunctionsApplicationBuilder builder = FunctionsApplication.CreateBuilder(args);

// Local runs only: the host window is titled with the path of dotnet; the project name tells the windows apart
LocalConsole.SetTitle(typeof(Program).Assembly);

// Under Aspire only: traces, metrics and logs over OTLP; without the endpoint of Aspire nothing is added (ADR 0028)
builder.AddObservability();

builder.ConfigureFunctionsWebApplication();

// The Service Bus client from its section (AppSettings.ServiceBus): the emulator locally, managed identity in Azure
IConfigurationSection serviceBus = builder.Configuration.GetSection(AppSettings.ServiceBus);
builder.Services.AddAzureClients(clients =>
{
    _ = clients.AddServiceBusClient(serviceBus);
    _ = clients.UseCredential(new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned));
});

builder.Services.AddSingleton(static s => s.GetRequiredService<ServiceBusClient>().CreateSender(TickMessages.Topic));
builder.Services.AddSingleton<ITickSender, ServiceBusTickSender>();
builder.Services.AddSingleton<TickIngressHandler>();

builder.Build().Run();
