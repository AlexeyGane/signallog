# Pester 5 tests for the VS Code files of the repository (AB#70, docs/standards/change-workflow.md, "Debugging
# beside a long script"): the PowerShell debug configurations and the rule that keeps personal settings out of Git.
# Run: Invoke-Pester -Path eng/scripts/tests -Output Detailed

BeforeAll {
    $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    # launch.json is JSON with comments, which ConvertFrom-Json reads
    $launch = Get-Content -Raw -LiteralPath (Join-Path -Path (Join-Path -Path $root -ChildPath '.vscode') `
            -ChildPath 'launch.json') | ConvertFrom-Json
    $configurations = @($launch.configurations)
    $ignore = Get-Content -LiteralPath (Join-Path -Path $root -ChildPath '.gitignore')
}

Describe 'VS Code debug configurations' {
    It 'has three PowerShell configurations' {
        $configurations.Count | Should -Be 3
        $configurations | ForEach-Object { $_.type | Should -Be 'PowerShell' }
    }

    It 'runs the current file first, in the extension terminal as F5 does without a configuration' {
        $configurations[0].request | Should -Be 'launch'
        $configurations[0].script | Should -Be '${file}'
        $configurations[0].PSObject.Properties.Name | Should -Not -Contain 'createTemporaryIntegratedConsole'
    }

    It 'runs the current file in a temporary extension terminal of its own' {
        $configurations[1].request | Should -Be 'launch'
        $configurations[1].script | Should -Be '${file}'
        $configurations[1].createTemporaryIntegratedConsole | Should -BeTrue
    }

    It 'attaches to the runspace of the terminal of a pwsh process' {
        $configurations[2].request | Should -Be 'attach'
        $configurations[2].runspaceId | Should -Be 1
    }

    It 'gives every configuration its own name' {
        @($configurations.name | Sort-Object -Unique).Count | Should -Be $configurations.Count
    }
}

Describe 'Personal VS Code settings' {
    It 'are ignored by Git, after the exception that would share them' {
        $exception = [array]::IndexOf($ignore, '!.vscode/settings.json')
        $rule = [array]::LastIndexOf($ignore, '.vscode/settings.json')
        $exception | Should -BeGreaterOrEqual 0
        # In .gitignore the last matching pattern wins
        $rule | Should -BeGreaterThan $exception
    }
}
