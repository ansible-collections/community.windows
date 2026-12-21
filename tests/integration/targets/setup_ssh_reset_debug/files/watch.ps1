[CmdletBinding()]
param (
    [Parameter(Mandatory)]
    [string]$LogPath,

    [int]$IntervalSeconds = 5
)

$ErrorActionPreference = 'Continue'

while ($true) {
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
            Where-Object State -ne Listen |
            Group-Object -Property State |
            ForEach-Object { "$($_.Name)=$($_.Count)" }

        $line = '{0} svc={1}/{2} pid={3} listen={4} conns=[{5}] {6} procs=[{7}]' -f @(
            (Get-Date -Format o), $svc.State, $svc.Status, $svc.ProcessId, $listen,
            ($conns -join ','), $counts, ($procs -join '; '))
    }
    catch {
        $line = '{0} watcher error: {1}' -f (Get-Date -Format o), $_
    }

    Add-Content -LiteralPath $LogPath -Value $line
    Start-Sleep -Seconds $IntervalSeconds
}
