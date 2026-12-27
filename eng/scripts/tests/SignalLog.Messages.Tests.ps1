# Pester 5 tests for eng/messages (ADR 0009, AB#112): what Get-TickMessage.ps1 shows of a kept snapshot, without Service
# Bus or a sign-in. Run: Invoke-Pester -Path eng/scripts/tests -Output Detailed

BeforeAll {
    $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $messages = Join-Path -Path (Join-Path -Path $root -ChildPath 'eng') -ChildPath 'messages'
    $script = Join-Path -Path $messages -ChildPath 'Get-TickMessage.ps1'
    $sample = Join-Path -Path (Join-Path -Path $messages -ChildPath 'samples') -ChildPath 'dead-letter.json'
    $ticks = @(& $script -Path $sample)
}

Describe 'Get-TickMessage (AB#112)' {
    It 'shows one object per tick of a compressed envelope, with its place in it' {
        $envelope = @($ticks | Where-Object SequenceNumber -EQ 1)
        $envelope.Index | Should -Be @(0, 1, 2)
        $envelope.EnvelopeId | Select-Object -Unique | Should -Be 'ad1c34a0fb7c'
        $envelope[0].TickId | Should -Match '^[0-9a-f-]{36}$'
        $envelope[0].TraceId | Should -Match '^[0-9a-f]{32}$'
        $envelope[0].InstrumentId | Should -Not -BeNullOrEmpty
        $envelope[0].Body | Should -Match '"instrumentId"'
    }

    It 'says which tick of the envelope is wrong, and why the message was dead-lettered' {
        $envelope = @($ticks | Where-Object SequenceNumber -EQ 1)
        $envelope[0].Error | Should -BeNullOrEmpty
        $envelope[1].Error | Should -Match '^/data/currency'
        # A price that is text by mistake is shown as it is
        $envelope[2].Error | Should -Match '^/data/price'
        $envelope[2].Price | Should -Be '31.4'
        $envelope[0].Reason | Should -Be 'Not a signallog.price.tick.v1 event'
        $envelope[0].ErrorDescription | Should -Match '^\[1\] /data/currency'
    }

    It 'shows a message with one tick, as before envelopes' {
        $single = $ticks | Where-Object SequenceNumber -EQ 2
        $single.Index | Should -BeNullOrEmpty
        $single.TickId | Should -Not -BeNullOrEmpty
    }

    It 'still shows a body that is no JSON or cannot be decompressed' {
        $text = $ticks | Where-Object SequenceNumber -EQ 3
        $text.Body | Should -Be 'not json'
        $text.Error | Should -Not -BeNullOrEmpty
        $damaged = $ticks | Where-Object SequenceNumber -EQ 4
        $damaged.EnvelopeId | Should -BeNullOrEmpty
        $damaged.Error | Should -Not -BeNullOrEmpty
    }

    It 'only peeks: no code of the reader takes, settles or sends a message' {
        $project = Join-Path -Path $messages -ChildPath 'SignalLog.MessageReader'
        $code = Get-ChildItem -LiteralPath $project -Filter *.cs |
            Get-Content -Raw
        $code | Should -Not -Match 'ReceiveMessage|CompleteMessage|AbandonMessage|DeferMessage'
        $code | Should -Not -Match 'CreateSender|PurgeMessages|DeleteMessages'
    }
}
