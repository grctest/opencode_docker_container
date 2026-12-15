#Requires -Version 5.1
<#
.SYNOPSIS
    Collects crash evidence from the OpenCode container into ./logs/<timestamp>/.
.DESCRIPTION
    Gathers everything needed to debug a container crash that 'docker logs' alone
    misses: container state (exit code, OOMKilled flag), host limits, OOM events,
    the Docker log, and OpenCode's own log directory from the data volume.
    Works whether the container is still running, exited, or already stopped.
.EXAMPLE
    .\postmortem.ps1
    # Dumps diagnostics for container 'opencode-web' into ./logs/<timestamp>/

    .\postmortem.ps1 -ContainerName my-container -Since 48h
#>

[CmdletBinding()]
param(
    [string]$ContainerName = $(if ($env:CONTAINER_NAME) { $env:CONTAINER_NAME } else { 'opencode-web' }),
    [string]$Since         = '24h'
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Stamp     = Get-Date -Format 'yyyyMMdd-HHmmss'
$OutDir    = Join-Path $ScriptDir "logs\$Stamp"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

Write-Host '==> Collecting diagnostics for container: ' -NoNewline
Write-Host "$ContainerName" -ForegroundColor Cyan
Write-Host '    Output: ' -NoNewline
Write-Host "$OutDir" -ForegroundColor Gray

$exists = docker ps -aq -f "name=^$ContainerName$" 2>$null
if (-not ($exists -and $exists.Trim())) {
    Write-Error "Container '$ContainerName' not found."
    exit 1
}

# State summary: exit code + OOMKilled is the first thing to read.
$summary = docker inspect "$ContainerName" `
    --format 'ExitCode={{.State.ExitCode}} OOMKilled={{.State.OOMKilled}} Error={{.State.Error}} Started={{.State.StartedAt}} Finished={{.State.FinishedAt}}' 2>$null
Write-Host '    State:  ' -NoNewline
Write-Host "$summary" -ForegroundColor Yellow

docker inspect "$ContainerName" 2>$null | Out-File -Encoding utf8 (Join-Path $OutDir 'inspect.json')
docker events --filter "container=$ContainerName" --since $Since --until (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss') 2>$null |
    Out-File -Encoding utf8 (Join-Path $OutDir 'docker-events.txt')
docker logs "$ContainerName" --timestamps 2>&1 | Out-File -Encoding utf8 (Join-Path $OutDir 'docker-logs.txt')
docker stats "$ContainerName" --no-stream 2>$null | Out-File -Encoding utf8 (Join-Path $OutDir 'docker-stats.txt')

# OpenCode's own structured logs live on the data volume and survive crashes.
docker cp "${ContainerName}:/home/opencode/.local/share/opencode/log" (Join-Path $OutDir 'opencode-log') 2>$null

Write-Host ''
Write-Host '==> Diagnostics collected.' -ForegroundColor Green
Write-Host "    Read inspect.json State.OOMKilled / ExitCode first, then docker-events.txt for 'oom' events."
