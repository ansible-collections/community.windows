[CmdletBinding()]
param (
    [Parameter(Mandatory)]
    [string]$LogPath,

    [int]$IntervalSeconds = 5
)

$ErrorActionPreference = 'Continue'

$defenderServices = 'WinDefend', 'WdNisSvc', 'MDCoreSvc', 'Sense'
$defenderDrivers = 'WdFilter', 'WdNisDrv', 'WdAiNisDrv', 'WdBoot', 'KslD'
$eventLogs = 'Microsoft-Windows-Windows Defender/Operational', 'System'

$lastRecord = @{}
foreach ($name in $eventLogs) {
    $latest = Get-WinEvent -LogName $name -MaxEvents 1 -ErrorAction SilentlyContinue
    $lastRecord[$name] = if ($latest) { $latest.RecordId } else { 0 }
}
$lastDefenderState = ''
$lastDefenderVersion = ''
$lastWfpCount = -1
$lastTcp = $null
$loop = 0
$wfpPath = Join-Path ([IO.Path]::GetDirectoryName($LogPath)) 'wfp_filters.xml'

Function Write-WatchLog {
    param ([string]$Message)
    $line = '{0} {1}' -f (Get-Date -Format o), $Message
    [IO.File]::AppendAllText($LogPath, "$line`r`n")
}

while ($true) {
    $loop++
    try {
        $svc = Get-CimInstance Win32_Service -Filter "Name='sshd'"
        $procs = Get-Process -Name sshd, sshd-session, sshd-auth -ErrorAction SilentlyContinue | ForEach-Object {
            '{0}[{1}] handles={2} ws={3}MB start={4:HH:mm:ss}' -f @(
                $_.Name, $_.Id, $_.HandleCount, [Math]::Round($_.WorkingSet64 / 1MB, 1), $_.StartTime)
        }
        $all = @(Get-Process)
        $counts = 'total={0} pwsh={1} powershell={2} conhost={3}' -f @(
            $all.Count,
            @($all | Where-Object Name -EQ pwsh).Count,
            @($all | Where-Object Name -EQ powershell).Count,
            @($all | Where-Object Name -EQ conhost).Count)
        $listen = @(Get-NetTCPConnection -LocalPort 22 -State Listen -ErrorAction SilentlyContinue).Count
        $conns = Get-NetTCPConnection -LocalPort 22 -ErrorAction SilentlyContinue |
            Where-Object State -NE Listen |
            Group-Object -Property State |
            ForEach-Object { "$($_.Name)=$($_.Count)" }

        $tcp = Get-CimInstance -ClassName Win32_PerfRawData_Tcpip_TCPv4
        $tcpInfo = 'tcp_resets={0} tcp_failures={1}' -f $tcp.ConnectionsReset, $tcp.ConnectionFailures
        if ($lastTcp) {
            $tcpInfo += ' (+{0}/+{1})' -f ($tcp.ConnectionsReset - $lastTcp.ConnectionsReset), ($tcp.ConnectionFailures - $lastTcp.ConnectionFailures)
        }
        $lastTcp = $tcp

        Write-WatchLog ('svc={0}/{1} pid={2} listen={3} conns=[{4}] {5} {6} procs=[{7}]' -f @(
                $svc.State, $svc.Status, $svc.ProcessId, $listen, ($conns -join ','), $tcpInfo, $counts, ($procs -join '; ')))
    }
    catch {
        Write-WatchLog "watcher error: $_"
    }

    try {
        $filter = ($defenderServices | ForEach-Object { "Name='$_'" }) -join ' OR '
        $state = @(
            Get-CimInstance -ClassName Win32_Service -Filter $filter
            Get-CimInstance -ClassName Win32_SystemDriver -Filter (($defenderDrivers | ForEach-Object { "Name='$_'" }) -join ' OR ')
        ) | Sort-Object -Property Name | ForEach-Object {
            '{0}={1}/{2}' -f $_.Name, $_.State, $_.StartMode
        }
        $state = $state -join ' '
        if ($state -ne $lastDefenderState) {
            Write-WatchLog "DEFENDER STATE $state"
            $lastDefenderState = $state
        }
    }
    catch {
        Write-WatchLog "defender state error: $_"
    }

    if ($loop % 6 -eq 1) {
        try {
            $mp = Get-MpComputerStatus -ErrorAction Stop
            $version = 'product={0} engine={1} signature={2} nis_engine={3} nis_signature={4}' -f @(
                $mp.AMProductVersion, $mp.AMEngineVersion, $mp.AntivirusSignatureVersion,
                $mp.NISEngineVersion, $mp.NISSignatureVersion)
            if ($version -ne $lastDefenderVersion) {
                Write-WatchLog "DEFENDER VERSION $version"
                $lastDefenderVersion = $version
            }
        }
        catch {
            Write-WatchLog "defender version error: $_"
        }

        try {
            $null = netsh.exe wfp show filters file="$wfpPath"
            $wfpCount = @(Select-String -LiteralPath $wfpPath -Pattern '<filterKey>' -SimpleMatch).Count
            Remove-Item -LiteralPath $wfpPath -Force -ErrorAction SilentlyContinue
            if ($wfpCount -ne $lastWfpCount) {
                Write-WatchLog "WFP FILTERS count=$wfpCount (was $lastWfpCount)"
                $lastWfpCount = $wfpCount
            }
        }
        catch {
            Write-WatchLog "wfp error: $_"
        }
    }

    foreach ($name in $eventLogs) {
        try {
            $newEvents = Get-WinEvent -LogName $name -FilterXPath "*[System[EventRecordID > $($lastRecord[$name])]]" -ErrorAction SilentlyContinue |
                Sort-Object -Property RecordId
            foreach ($evt in $newEvents) {
                $msg = if ($evt.Message) { ($evt.Message -split "`r?`n" | Where-Object { $_ }) -join ' | ' } else { '' }
                if ($msg.Length -gt 400) {
                    $msg = $msg.Substring(0, 400) + '...'
                }
                Write-WatchLog ('EVENT {0:o} [{1}] {2} {3}: {4}' -f $evt.TimeCreated, $name, $evt.Id, $evt.ProviderName, $msg)
                $lastRecord[$name] = $evt.RecordId
            }
        }
        catch {
            Write-WatchLog "event error ${name}: $_"
        }
    }

    Start-Sleep -Seconds $IntervalSeconds
}
