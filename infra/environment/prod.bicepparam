using 'main.bicep'

param environment = 'prod'

// 0.1 GB a day is at most about 3 GB a month: within the observability line of ADR 0000. Raise it with care
param logDailyCapGb = '0.1'
