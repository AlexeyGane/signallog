# Pester 5 tests for the desired state of Azure Boards (eng/azure-devops/boards.settings.psd1, ADR 0003). The change
# scripts copy acceptance criteria from this file, and Initialize-AzureBoards.ps1 reads it as a whole: a single quote
# that is not doubled inside a criterion makes the file unreadable, as it did after AB#5.
# Run: Invoke-Pester -Path eng/scripts/tests -Output Detailed

BeforeDiscovery {
    $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $path = Join-Path -Path (Join-Path -Path (Join-Path -Path $root -ChildPath 'eng') -ChildPath 'azure-devops') `
        -ChildPath 'boards.settings.psd1'
    $settings = Import-PowerShellDataFile -LiteralPath $path

    function Get-WorkItemTree([object[]] $Items) {
        foreach ($item in $Items) {
            $item
            if ($item.ContainsKey('Children')) { Get-WorkItemTree $item.Children }
        }
    }

    $stories = @(Get-WorkItemTree $settings.WorkItems | Where-Object { $_.Type -eq 'User Story' } |
            ForEach-Object { @{ Title = $_.Title; Story = $_ } })
}

Describe 'Azure Boards settings' -ForEach @(@{ Count = $stories.Count }) {
    It 'is a valid PowerShell data file with stories' {
        # Discovery has read the file; a file that does not parse fails before any test runs
        $Count | Should -BeGreaterThan 0
    }

    It 'gives the story <Title> an area and acceptance criteria' -ForEach $stories {
        $Story.Area | Should -Not -BeNullOrEmpty
        $Story.AcceptanceCriteria | Should -Not -BeNullOrEmpty
    }
}
