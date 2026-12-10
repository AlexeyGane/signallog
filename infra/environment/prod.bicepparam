using 'main.bicep'

param environment = 'prod'

// 0.1 GB a day is at most about 3 GB a month: within the observability line of ADR 0000. Raise it with care
param logDailyCapGb = '0.1'

// The app registration SignalLog Ingress (eng/azure/Initialize-IngressApplication.ps1): not a secret, only the
// audience of the tokens that the ingress accepts
param ingressClientId = 'd7a0ca59-18ae-4d68-9aac-1902ad55f250'
