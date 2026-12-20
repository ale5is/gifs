$ErrorActionPreference = 'Stop'

Describe 'Gasmoxian local two-client support' {
    BeforeAll {
        $networkRoot = Split-Path -Parent $PSScriptRoot
        $launcherPath = Join-Path $networkRoot 'Start-LocalHost.ps1'
        $clientSourcePath = Join-Path $networkRoot 'GClient\GASMOX_CLIENT.cpp'
        $readmePath = Join-Path $networkRoot 'LOCAL-HOST-README.txt'
        $launcher = Get-Content -LiteralPath $launcherPath -Raw
        $clientSource = Get-Content -LiteralPath $clientSourcePath -Raw
        $readme = Get-Content -LiteralPath $readmePath -Raw
    }

    It 'keeps the launcher PowerShell syntax valid' {
        $tokens = $null
        $parseErrors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($launcherPath, [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty
    }

    It 'defaults to one client and accepts only one or two' {
        $launcher | Should -Match '\[ValidateSet\(1, 2\)\]\s*\[int\]\$ClientCount\s*=\s*1'
    }

    It 'starts one local server and writes the shared endpoint once' {
        ([regex]::Matches($launcher, 'Start-Process -FilePath \$serverExe')).Count | Should -Be 1
        ([regex]::Matches($launcher, 'Set-Content -LiteralPath \$hostFile')).Count | Should -Be 1
    }

    It 'starts independent DuckStation and GClient processes for each requested player' {
        $launcher | Should -Match '\$clientNames\s*=\s*if\s*\(\$ClientCount\s*-eq\s*2\)\s*\{\s*@\(''Player1'',\s*''Player2''\)'
        $launcher | Should -Match 'for\s*\(\$index\s*=\s*0;\s*\$index\s*-lt\s*\$ClientCount'
        $launcher | Should -Match 'Start-Process -FilePath \$DuckStationExe'
        $launcher | Should -Match "Start-Process -FilePath \`$clientExe -ArgumentList @\(\`$clientNames\[\`$index\], '--duckstation-pid', \[string\]\`$duck.Id\)"
        $launcher | Should -Match '\$sessionState\.clientPids'
        $launcher | Should -Match '\$sessionState\.duckStationPids'
        $launcher | Should -Match 'if \(\$ClientCount -eq 1\) \{ ''gclient'' \} else \{ "gclient-\$playerNumber" \}'
        $launcher | Should -Match 'for \(\$existing = 0; \$existing -lt \$clientProcesses\.Count; \$existing\+\+\)'
    }

    It 'cleans up every client and DuckStation process with executable-path verification' {
        $launcher | Should -Match 'foreach \(\$client in \$clientProcesses\)'
        $launcher | Should -Match 'foreach \(\$duck in \$duckProcesses\)'
        $launcher | Should -Match 'Stop-VerifiedProcess'
        $launcher | Should -Match '\[IO\.Path\]::GetFullPath\(\[string\]\$info\.ExecutablePath\)'
    }

    It 'parses an explicit DuckStation PID and bypasses interactive selection' {
        $clientSource | Should -Match 'ParseGClientArguments'
        $clientSource | Should -Match '--duckstation-pid'
        $clientSource | Should -Match 'ParsePositivePid'
        $clientSource | Should -Match 'requestedDuckStationFound'
        $clientSource | Should -Match 'duckstation_%s'
        $clientSource | Should -Match "procName\[strlen\(duckTemplate\)\] == '-'"
        $clientSource | Should -Match 'else if \(numDuckInstances > 1\)'
        $clientSource | Should -Match 'if \(arguments\.hasDuckStationPid\)'
    }

    It 'retains the legacy positional nickname and rejects malformed argument lists' {
        $clientSource | Should -Match 'parsed->nickname = arg'
        $clientSource | Should -Match 'parsed->hasDuckStationPid \|\| i \+ 1 >= argc'
        $clientSource | Should -Match 'arg\[0\] == ''-'' && arg\[1\] == ''-'''
        $clientSource | Should -Match 'parsed > \(0xFFFFFFFFul - nextDigit\) / 10ul'
        $clientSource | Should -Match 'Usage: GClient\.exe \[Nickname\] \[--duckstation-pid <PID>\]'
    }

    It 'documents the two-player command and PID-pinned client mode' {
        $readme | Should -Match 'Start-LocalHost\.bat -ClientCount 2'
        $readme | Should -Match 'GClient Player1 y GClient Player2'
        $readme | Should -Match 'duckstation_<PID>'
        $readme | Should -Match 'sin mostrar el selector interactivo'
    }
}
