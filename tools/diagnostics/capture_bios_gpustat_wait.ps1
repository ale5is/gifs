param(
    [string]$HostName = '127.0.0.1',
    [int]$Port = 19003,
    [int]$TimeoutSeconds = 180,
    [int]$MaxQueueHits = 512,
    [switch]$GameVsyncOnly,
    [switch]$RequireInterlace
)

$ErrorActionPreference = 'Stop'

$BiosGpuQueue = [Convert]::ToUInt32('BFC03F8C', 16)
$BiosBranch = [Convert]::ToUInt32('80059D58', 16)
$BiosLoop = [Convert]::ToUInt32('80059D84', 16)
$BiosTest = [Convert]::ToUInt32('80059D94', 16)
$BiosAfter = [Convert]::ToUInt32('80059D9C', 16)
$GameVsyncInitialSample = [Convert]::ToUInt32('80075418', 16) # after lw s0,0(v0): initial GPUSTAT is in s0
$GameVsyncGate = [Convert]::ToUInt32('80075434', 16)          # pre-branch: tests GPUSTAT bit 22 (interlace)
$GameVsyncPrecheck = [Convert]::ToUInt32('80075454', 16)      # pre-branch: first current-vs-initial bit-31 check
$GameVsyncSample = [Convert]::ToUInt32('80075460', 16) # lw v0 has completed; raw GPUSTAT is in v0
$GameVsyncTest = [Convert]::ToUInt32('8007546C', 16)   # masked bit-31 difference in v0
$GameVsyncAfter = [Convert]::ToUInt32('80075474', 16)  # VSync wait returned
if ($GameVsyncOnly) {
    $BreakpointAddresses = @($GameVsyncInitialSample, $GameVsyncGate, $GameVsyncPrecheck, $GameVsyncSample, $GameVsyncTest)
}
else {
    $BreakpointAddresses = @($BiosGpuQueue, $BiosBranch, $BiosLoop, $BiosTest, $BiosAfter, $GameVsyncInitialSample, $GameVsyncGate, $GameVsyncPrecheck, $GameVsyncSample, $GameVsyncTest)
}
if ($MaxQueueHits -lt 1) { throw 'MaxQueueHits must be at least 1.' }
if ($TimeoutSeconds -lt 1) { throw 'TimeoutSeconds must be at least 1.' }

function Send-RspPacket {
    param([System.Net.Sockets.NetworkStream]$Stream, [string]$Payload)
    $bytes = [Text.Encoding]::ASCII.GetBytes($Payload)
    $checksum = 0
    foreach ($byte in $bytes) { $checksum = ($checksum + [int]$byte) -band 0xFF }
    $packet = [Text.Encoding]::ASCII.GetBytes(('${0}#{1:x2}' -f $Payload, $checksum))
    $Stream.Write($packet, 0, $packet.Length)
}

function Receive-RspPacket {
    param([System.Net.Sockets.NetworkStream]$Stream, [int]$TimeoutMs)
    $Stream.ReadTimeout = $TimeoutMs
    while ($true) {
        $value = $Stream.ReadByte()
        if ($value -lt 0) { throw 'DuckStation closed the GDB connection.' }
        if ($value -eq 36) { break } # '$'
    }

    $payload = [System.Collections.Generic.List[byte]]::new()
    while ($true) {
        $value = $Stream.ReadByte()
        if ($value -lt 0) { throw 'DuckStation closed a partial GDB packet.' }
        if ($value -eq 35) { break } # '#'
        $payload.Add([byte]$value)
    }
    $checksumBytes = [byte[]]::new(2)
    $read = 0
    while ($read -lt 2) {
        $count = $Stream.Read($checksumBytes, $read, 2 - $read)
        if ($count -le 0) { throw 'Incomplete GDB checksum.' }
        $read += $count
    }
    $receivedChecksum = [Text.Encoding]::ASCII.GetString($checksumBytes)
    $sum = 0
    foreach ($byte in $payload) { $sum = ($sum + [int]$byte) -band 0xFF }
    $expectedChecksum = '{0:x2}' -f $sum
    if ($receivedChecksum.ToLowerInvariant() -ne $expectedChecksum) {
        $Stream.WriteByte(45) # '-'
        throw "GDB checksum mismatch: expected $expectedChecksum, got $receivedChecksum."
    }
    $Stream.WriteByte(43) # '+'
    return [Text.Encoding]::ASCII.GetString($payload.ToArray())
}

function Invoke-RspCommand {
    param(
        [System.Net.Sockets.NetworkStream]$Stream,
        [string]$Payload,
        [int]$TimeoutMs = 10000
    )
    Send-RspPacket -Stream $Stream -Payload $Payload
    return Receive-RspPacket -Stream $Stream -TimeoutMs $TimeoutMs
}

function Convert-HexToBytes {
    param([string]$Hex)
    if (($Hex.Length % 2) -ne 0) { throw "Invalid odd-length hex string: $Hex" }
    $bytes = [byte[]]::new($Hex.Length / 2)
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        $bytes[$i] = [Convert]::ToByte($Hex.Substring($i * 2, 2), 16)
    }
    return ,$bytes
}

function Get-RspRegister {
    param([System.Net.Sockets.NetworkStream]$Stream, [int]$Number)
    $response = Invoke-RspCommand -Stream $Stream -Payload ('p{0:x}' -f $Number)
    if ([string]::IsNullOrWhiteSpace($response) -or $response.StartsWith('E')) {
        throw "Could not read RSP register p$('{0:x}' -f $Number): $response"
    }
    $bytes = Convert-HexToBytes $response
    return [BitConverter]::ToUInt32($bytes, 0)
}

function Set-RspBreakpoint {
    param([System.Net.Sockets.NetworkStream]$Stream, [uint32]$Address, [bool]$Enabled)
    $operation = if ($Enabled) { 'Z1' } else { 'z1' }
    $response = Invoke-RspCommand -Stream $Stream -Payload ('{0},{1:x8},4' -f $operation, $Address)
    if ($response -ne 'OK') { throw "Breakpoint operation failed at 0x$('{0:X8}' -f $Address): $response" }
}

function Get-BiosSnapshot {
    param([System.Net.Sockets.NetworkStream]$Stream, [string]$Stage)
    $result = [ordered]@{
        stage = $Stage
        pc = Get-RspRegister $Stream 0x25
        t0 = Get-RspRegister $Stream 8
        t1 = Get-RspRegister $Stream 9
        t2 = Get-RspRegister $Stream 10
        t3 = Get-RspRegister $Stream 11
        t4 = Get-RspRegister $Stream 12
        t5 = Get-RspRegister $Stream 13
        t6 = Get-RspRegister $Stream 14
        v0 = Get-RspRegister $Stream 2
        v1 = Get-RspRegister $Stream 3
        a0 = Get-RspRegister $Stream 4
        a1 = Get-RspRegister $Stream 5
        status = Get-RspRegister $Stream 0x20
        cause = Get-RspRegister $Stream 0x24
    }
    # Never read GPUSTAT through GDB: that MMIO read synchronizes pending CRTC
    # time. The BIOS CPU samples are already present in v1 (initial), t4
    # (current), and t6 (masked difference).
    return $result
}

function Get-GameVsyncSnapshot {
    param([System.Net.Sockets.NetworkStream]$Stream, [string]$Stage)
    $result = [ordered]@{
        stage = $Stage
        pc = Get-RspRegister $Stream 0x25
        v0 = Get-RspRegister $Stream 2
        v1 = Get-RspRegister $Stream 3
        a0 = Get-RspRegister $Stream 4
        s0 = Get-RspRegister $Stream 0x10
        ra = Get-RspRegister $Stream 0x1F
        status = Get-RspRegister $Stream 0x20
        cause = Get-RspRegister $Stream 0x24
    }
    if ($Stage -eq 'initial_sample') {
        $result.initial_bit19 = ($result.s0 -shr 19) -band 1
        $result.initial_bit22 = ($result.s0 -shr 22) -band 1
        $result.initial_bit31 = ($result.s0 -shr 31) -band 1
    }
    elseif ($Stage -eq 'interlace_gate') {
        $result.interlace_mask = $result.v0
        $result.interlace_enabled = ($result.v0 -ne 0)
        $result.gate_skips_wait = ($result.v0 -eq 0)
    }
    elseif ($Stage -eq 'precheck') {
        $result.precheck_difference = $result.v0
        $result.precheck_bit31_changed = (($result.v0 -band 0x80000000) -ne 0)
    }
    elseif ($Stage -in @('gpu_sample', 'next_loop_sample')) {
        $result.initial_bit31 = ($result.s0 -shr 31) -band 1
        $result.sample_bit31 = ($result.v0 -shr 31) -band 1
        $result.bit31_changed = ($result.initial_bit31 -ne $result.sample_bit31)
    }
    elseif ($Stage -eq 'loop_test') {
        $result.masked_difference = $result.v0
        $result.branch_should_loop = ($result.v0 -eq 0)
    }
    return $result
}

function Continue-UntilTarget {
    param(
        [System.Net.Sockets.NetworkStream]$Stream,
        [uint32[]]$Targets,
        [int]$TimeoutMs,
        [int]$MaxHits
    )
    $queueWrites = [System.Collections.Generic.List[object]]::new()
    while ($true) {
        $script:ContinueInFlight = $true
        $script:EmulatorPaused = $false
        $stop = Invoke-RspCommand -Stream $Stream -Payload 'c' -TimeoutMs $TimeoutMs
        $script:ContinueInFlight = $false
        $script:EmulatorPaused = $true
        $pc = Get-RspRegister $Stream 0x25
        if ($Targets -contains $pc) {
            return [pscustomobject]@{ Stop = $stop; PC = $pc; QueueWrites = $queueWrites.ToArray(); Unexpected = $false }
        }
        if ($pc -ne $BiosGpuQueue) {
            return [pscustomobject]@{ Stop = $stop; PC = $pc; QueueWrites = $queueWrites.ToArray(); Unexpected = $true }
        }
        $word = Get-RspRegister $Stream 4
        $queueWrites.Add([ordered]@{
            pc = $pc
            a0 = $word
            opcode = ($word -shr 24) -band 0xFF
            parameter = $word -band 0x00FFFFFF
            ra = Get-RspRegister $Stream 0x1F
        })
        if ($queueWrites.Count -ge $MaxHits) {
            return [pscustomobject]@{ Stop = $stop; PC = $pc; QueueWrites = $queueWrites.ToArray(); Unexpected = $true }
        }
    }
}

function Invoke-GameVsyncCapture {
    param(
        [System.Net.Sockets.NetworkStream]$Stream,
        [int]$TimeoutMs,
        [int]$MaxHits,
        [System.Collections.Generic.List[object]]$QueueHistory,
        [System.Collections.Generic.List[uint32]]$Installed,
        [switch]$RequireInterlace
    )
    $gameStop = Continue-UntilTarget -Stream $Stream -Targets @($GameVsyncInitialSample, $GameVsyncGate, $GameVsyncPrecheck, $GameVsyncSample, $GameVsyncTest) -TimeoutMs $TimeoutMs -MaxHits $MaxHits
    $QueueHistory.AddRange([object[]]$gameStop.QueueWrites)
    if ($gameStop.Unexpected) { throw "Unexpected/limited game VSync stop at 0x$('{0:X8}' -f $gameStop.PC). Partial queue history follows." }

    if ($RequireInterlace) {
        $foundInterlace = $false
        for ($skip = 0; $skip -lt 100; $skip++) {
            $stage = switch ($gameStop.PC) {
                $GameVsyncInitialSample { 'initial_sample'; break }
                $GameVsyncGate { 'interlace_gate'; break }
                $GameVsyncPrecheck { 'precheck'; break }
                $GameVsyncSample { 'gpu_sample'; break }
                $GameVsyncTest { 'loop_test'; break }
                default { 'unknown' }
            }
            $probe = Get-GameVsyncSnapshot -Stream $Stream -Stage $stage
            $skipNonInterlaced = ($stage -eq 'initial_sample' -and $probe.initial_bit22 -eq 0) -or ($stage -eq 'interlace_gate' -and $probe.gate_skips_wait)
            if (-not $skipNonInterlaced) { $foundInterlace = $true; break }
            Write-Host ("Skipping non-interlaced VSync call at 0x{0:X8} (s0=0x{1:X8}); waiting for interlace." -f $gameStop.PC, $probe.s0)
            $gameStop = Continue-UntilTarget -Stream $Stream -Targets @($GameVsyncInitialSample, $GameVsyncGate, $GameVsyncPrecheck, $GameVsyncSample, $GameVsyncTest) -TimeoutMs $TimeoutMs -MaxHits $MaxHits
            $QueueHistory.AddRange([object[]]$gameStop.QueueWrites)
            if ($gameStop.Unexpected) { throw "Unexpected/limited game VSync stop while waiting for interlace at 0x$('{0:X8}' -f $gameStop.PC)." }
        }
        if (-not $foundInterlace) { throw 'Interlaced VSync was not observed within 100 game VSync stops.' }
    }
    Write-Host ('Game VSync first stop: ' + $gameStop.Stop)

    Set-RspBreakpoint -Stream $Stream -Address $GameVsyncAfter -Enabled $true
    $Installed.Add($GameVsyncAfter)
    $seenLoopTest = $false
    for ($i = 0; $i -lt 8; $i++) {
        $stage = switch ($gameStop.PC) {
            $GameVsyncInitialSample { 'initial_sample'; break }
            $GameVsyncGate { 'interlace_gate'; break }
            $GameVsyncPrecheck { 'precheck'; break }
            $GameVsyncSample { if ($seenLoopTest) { 'next_loop_sample' } else { 'gpu_sample' }; break }
            $GameVsyncTest { 'loop_test'; break }
            $GameVsyncAfter { 'after_wait'; break }
            default { 'unknown' }
        }
        Write-Host ("Game VSync stage {0}: {1}" -f $stage, $gameStop.Stop)
        (Get-GameVsyncSnapshot -Stream $Stream -Stage $stage) | ConvertTo-Json -Depth 5
        if ($gameStop.PC -eq $GameVsyncAfter) { break }
        if ($gameStop.PC -eq $GameVsyncTest) { $seenLoopTest = $true }
        elseif ($gameStop.PC -eq $GameVsyncSample -and $seenLoopTest) { break }

        $gameStop = Continue-UntilTarget -Stream $Stream -Targets @($GameVsyncInitialSample, $GameVsyncGate, $GameVsyncPrecheck, $GameVsyncSample, $GameVsyncTest, $GameVsyncAfter) -TimeoutMs $TimeoutMs -MaxHits $MaxHits
        $QueueHistory.AddRange([object[]]$gameStop.QueueWrites)
        if ($gameStop.Unexpected) { throw "Unexpected/limited game VSync follow-up stop at 0x$('{0:X8}' -f $gameStop.PC). Partial queue history follows." }
    }
}

$client = [System.Net.Sockets.TcpClient]::new()
$stream = $null
$installed = [System.Collections.Generic.List[uint32]]::new()
$queueHistory = [System.Collections.Generic.List[object]]::new()
$script:ContinueInFlight = $false
$script:EmulatorPaused = $false
$biosAfterReached = $false

try {
    $client.Connect($HostName, $Port)
    $stream = $client.GetStream()
    Write-Host ('GDB stop status: ' + (Invoke-RspCommand -Stream $stream -Payload '?'))

    foreach ($address in $BreakpointAddresses) {
        Set-RspBreakpoint -Stream $stream -Address $address -Enabled $true
        $installed.Add($address)
    }

    $timeoutMs = $TimeoutSeconds * 1000
    if ($GameVsyncOnly) {
        Write-Host "Game VSync-only capture: waiting for the game's bit-31 loop."
        Invoke-GameVsyncCapture -Stream $stream -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits -QueueHistory $queueHistory -Installed $installed -RequireInterlace:$RequireInterlace
    }
    else {
    $firstStop = Continue-UntilTarget -Stream $stream -Targets @($BiosBranch, $BiosLoop, $BiosTest, $BiosAfter) -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits
    $queueHistory.AddRange([object[]]$firstStop.QueueWrites)
    Write-Host ('First stop: ' + $firstStop.Stop)
    if ($firstStop.Unexpected) { throw "Unexpected/limited stop at 0x$('{0:X8}' -f $firstStop.PC). Partial queue history follows." }
    $first = Get-BiosSnapshot -Stream $stream -Stage 'first_stop'
    $first.pc = $firstStop.PC
    $first | ConvertTo-Json -Depth 5

    if ($firstStop.PC -eq $BiosBranch -and $first.t0 -ne 0) {
        $next = Continue-UntilTarget -Stream $stream -Targets @($BiosLoop, $BiosTest, $BiosAfter) -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits
        $queueHistory.AddRange([object[]]$next.QueueWrites)
        if ($next.Unexpected) { throw "Unexpected/limited stop at 0x$('{0:X8}' -f $next.PC). Partial queue history follows." }
        Write-Host ('Wait-path stop: ' + $next.Stop)
        $second = Get-BiosSnapshot -Stream $stream -Stage 'wait_path_stop'
        $second.pc = $next.PC
        $second | ConvertTo-Json -Depth 5

        if ($next.PC -eq $BiosLoop) {
            $test = Continue-UntilTarget -Stream $stream -Targets @($BiosTest, $BiosAfter) -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits
            $queueHistory.AddRange([object[]]$test.QueueWrites)
            if ($test.Unexpected) { throw "Unexpected/limited stop at 0x$('{0:X8}' -f $test.PC). Partial queue history follows." }
            Write-Host ('First loop-test stop: ' + $test.Stop)
            $third = Get-BiosSnapshot -Stream $stream -Stage 'first_loop_test'
            $third.pc = $test.PC
            $third | ConvertTo-Json -Depth 5
            if ($test.PC -eq $BiosTest) {
                $branch = Continue-UntilTarget -Stream $stream -Targets @($BiosLoop, $BiosAfter) -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits
                $queueHistory.AddRange([object[]]$branch.QueueWrites)
                if ($branch.Unexpected) { throw "Unexpected/limited branch stop at 0x$('{0:X8}' -f $branch.PC). Partial queue history follows." }
                Write-Host ('Executed loop branch: ' + $branch.Stop)
                (Get-BiosSnapshot -Stream $stream -Stage 'branch_result') | ConvertTo-Json -Depth 5
            }
        }
        elseif ($next.PC -eq $BiosTest) {
            (Get-BiosSnapshot -Stream $stream -Stage 'first_loop_test') | ConvertTo-Json -Depth 5
            $branch = Continue-UntilTarget -Stream $stream -Targets @($BiosLoop, $BiosAfter) -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits
            $queueHistory.AddRange([object[]]$branch.QueueWrites)
            if ($branch.Unexpected) { throw "Unexpected/limited branch stop at 0x$('{0:X8}' -f $branch.PC). Partial queue history follows." }
            Write-Host ('Executed loop branch: ' + $branch.Stop)
            (Get-BiosSnapshot -Stream $stream -Stage 'branch_result') | ConvertTo-Json -Depth 5
        }
    }
    elseif ($firstStop.PC -eq $BiosLoop) {
        $test = Continue-UntilTarget -Stream $stream -Targets @($BiosTest, $BiosAfter) -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits
        $queueHistory.AddRange([object[]]$test.QueueWrites)
        if ($test.Unexpected) { throw "Unexpected/limited stop at 0x$('{0:X8}' -f $test.PC). Partial queue history follows." }
        Write-Host ('First loop-test stop: ' + $test.Stop)
        $second = Get-BiosSnapshot -Stream $stream -Stage 'first_loop_test'
        $second.pc = $test.PC
        $second | ConvertTo-Json -Depth 5
        if ($test.PC -eq $BiosTest) {
            $branch = Continue-UntilTarget -Stream $stream -Targets @($BiosLoop, $BiosAfter) -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits
            $queueHistory.AddRange([object[]]$branch.QueueWrites)
            if ($branch.Unexpected) { throw "Unexpected/limited branch stop at 0x$('{0:X8}' -f $branch.PC). Partial queue history follows." }
            Write-Host ('Executed loop branch: ' + $branch.Stop)
            (Get-BiosSnapshot -Stream $stream -Stage 'branch_result') | ConvertTo-Json -Depth 5
        }
    }
    elseif ($firstStop.PC -eq $BiosTest) {
        $second = Get-BiosSnapshot -Stream $stream -Stage 'first_loop_test'
        $second | ConvertTo-Json -Depth 5
        $branch = Continue-UntilTarget -Stream $stream -Targets @($BiosLoop, $BiosAfter) -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits
        $queueHistory.AddRange([object[]]$branch.QueueWrites)
        if ($branch.Unexpected) { throw "Unexpected/limited branch stop at 0x$('{0:X8}' -f $branch.PC). Partial queue history follows." }
        Write-Host ('Executed loop branch: ' + $branch.Stop)
        (Get-BiosSnapshot -Stream $stream -Stage 'branch_result') | ConvertTo-Json -Depth 5
    }
    elseif ($firstStop.PC -eq $BiosBranch) {
        $branch = Continue-UntilTarget -Stream $stream -Targets @($BiosAfter) -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits
        $queueHistory.AddRange([object[]]$branch.QueueWrites)
        if ($branch.Unexpected) { throw "Unexpected/limited branch stop at 0x$('{0:X8}' -f $branch.PC). Partial queue history follows." }
        Write-Host ('Executed t0==0 branch: ' + $branch.Stop)
        (Get-BiosSnapshot -Stream $stream -Stage 'branch_result') | ConvertTo-Json -Depth 5
    }

    $currentPc = Get-RspRegister $stream 0x25
    $biosAfterReached = ($currentPc -eq $BiosAfter)
    if ($biosAfterReached) {
        Write-Host 'BIOS branch reached 0x80059D9C; continuing to the game VSync bit-31 loop.'
        Invoke-GameVsyncCapture -Stream $stream -TimeoutMs $timeoutMs -MaxHits $MaxQueueHits -QueueHistory $queueHistory -Installed $installed -RequireInterlace:$RequireInterlace
    }
    else {
        Write-Host ('BIOS wait did not reach 0x80059D9C (final PC=0x{0:X8}); game VSync capture skipped.' -f $currentPc)
    }
    }

    Write-Host 'GPU queue submissions through BIOS helper BFC03F8C:'
    $queueHistory | ConvertTo-Json -Depth 5
    Write-Host 'CPU remains paused; no continue command is sent after the final snapshot.'
}
catch {
    Write-Error $_
    exit 1
}
finally {
    if ($null -ne $stream) {
        if ($script:ContinueInFlight -or ($installed.Count -gt 0 -and -not $script:EmulatorPaused)) {
            try {
                $stream.WriteByte(3) # RSP interrupt; stop the emulated CPU before cleanup
                [void](Receive-RspPacket -Stream $stream -TimeoutMs 5000)
                $script:ContinueInFlight = $false
                $script:EmulatorPaused = $true
            }
            catch { Write-Warning "Could not confirm a paused CPU after interrupt: $_" }
        }
        if ($script:EmulatorPaused) {
            for ($i = $installed.Count - 1; $i -ge 0; $i--) {
                $address = $installed[$i]
                try { Set-RspBreakpoint -Stream $stream -Address $address -Enabled $false }
                catch { Write-Warning "Could not clear temporary breakpoint at 0x$('{0:X8}' -f $address): $_" }
            }
        }
        else {
            Write-Warning 'CPU pause was not confirmed; leaving temporary breakpoints in place rather than changing a running target.'
        }
        if ($queueHistory.Count -gt 0) {
            Write-Host 'Captured GPU queue submissions through BFC03F8C (including partial captures):'
            $queueHistory | ConvertTo-Json -Depth 5
        }
        $stream.Dispose()
    }
    $client.Dispose()
}
