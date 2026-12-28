# Settings of the two checks that a function app starts (ADR 0023 revision 3): Test-FunctionAppStart.ps1 before the
# merge and Wait-FunctionAppStart.ps1 after a deployment. They change how long and how often the checks look, not what
# counts as started, so the owner may tune them without touching a script.
@{
    # Before the merge: the worker of each published app, started without a Functions host
    Worker = @{
        # An assumption: a worker connected within 5 seconds on two cores (AB#111, 2026-12-26); a busy runner gets
        # twelve times as long before its worker counts as stuck
        TimeoutSeconds   = 60

        # An assumption: how often the check looks for the connection. It only rounds the reported time, and a worker
        # connects after 300 milliseconds or more
        PollMilliseconds = 100

        # Values for the app settings that main.bicep computes at the deployment. They only need the right form: the
        # worker builds its clients from them at the start and connects to none. The domain .invalid never resolves
        # [rfc-2606] https://www.rfc-editor.org/rfc/rfc2606
        # A new setting with a computed value fails the check until it has a line here
        StandIns         = @{
            'AzureWebJobsStorage__accountName'      = 'storage'
            'APPLICATIONINSIGHTS_CONNECTION_STRING' =
                'InstrumentationKey=00000000-0000-0000-0000-000000000000;IngestionEndpoint=https://insights.invalid/'
            'ServiceBus__fullyQualifiedNamespace'   = 'servicebus.example.invalid'
            'Cosmos__AccountEndpoint'               = 'https://cosmos.example.invalid:443/'
            'Cosmos__DatabaseName'                  = 'signallog'
            'Demo__EnvelopeMaxTicks'                = '100'
            'Ingress__BaseAddress'                  = 'https://gateway.example.invalid/'
            'Ingress__Audience'                     = 'api://00000000-0000-0000-0000-000000000000'
        }
    }

    # After a deployment: the Functions host of each app, asked through Azure Resource Manager
    Host   = @{
        # Replies "Running" in a row, and the pause between two rounds. One reply proves nothing: on 2026-12-25 the
        # host of the broken ingress restarted 65 times in 6 minutes 35 seconds, every 6 seconds, and reported once
        # that it had started. Three replies cover 20 seconds, more than three such restarts
        RunningReplies        = 3
        PauseSeconds          = 10

        # An assumption: in the deployments of 2026-12-23 and 2026-12-25 Azure had the functions of a new package 3 to 6
        # seconds after the upload, and three replies take 20 seconds more; the limit leaves room for a slow start and
        # still fails well within the 30 minutes of the job
        TimeoutSeconds        = 180

        # An assumption: the request also wakes an app without instances, so it gets longer than the 30 seconds after
        # which Flex Consumption gives up the start of an app
        # [ms-flex-consumption-plan] https://learn.microsoft.com/azure/azure-functions/flex-consumption-plan
        RequestTimeoutSeconds = 45
    }
}
