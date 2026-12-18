using 'main.bicep'

param environment = 'prod'

// 0.1 GB a day is at most about 3 GB a month: within the observability line of ADR 0000. Raise it with care
param logDailyCapGb = '0.1'

// The app registration SignalLog Ingress (eng/azure/Initialize-IngressApplication.ps1): not a secret, only the
// audience of the tokens that the ingress accepts
param ingressClientId = 'd7a0ca59-18ae-4d68-9aac-1902ad55f250'

// The app registration SignalLog Ingestion API (eng/azure/Initialize-IngestionApi.ps1): the audience of the tokens
// that the gateway accepts from the producers
param ingestionApiClientId = '059a3002-5303-4e01-aa6a-91ab47c2b3d3'

// The app registration SignalLog Query (eng/azure/Initialize-QueryApplication.ps1): the audience of the tokens that
// the Query API accepts from API Management
param queryClientId = '8366b735-04b8-4740-b19c-a83cd655e81b'

// API Management requires an address for its notifications; the no-reply address of the owner's GitHub account keeps
// a personal address out of the repository
param apiManagementPublisherEmail = '30959257+AlexeyGane@users.noreply.github.com'

// The owner reads the data of prod with his own account (ADR 0005 revision 3): an object ID, not a secret
param dataReaderPrincipalIds = [
  '7d64b9e5-306f-45b5-a7b5-a29b48562dd2'
]

// id-signallog-github-prod, the identity of the deploy job of iac.yml (infra/subscription): it loads the reference
// data into Cosmos DB after the template (ADR 0025). An object ID, not a secret
param referenceDataWriterPrincipalIds = [
  'b12e99a8-5a9c-4d27-8cfc-13fd7d9832b8'
]
