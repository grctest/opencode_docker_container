#Requires -Version 5.1
<#
.SYNOPSIS
    Starts the OpenCode web container with security hardening.
.DESCRIPTION
    Creates and starts a Docker container from the opencode-web image.
    Mounts your projects directory to /workspace, maps port 9090,
    and applies security-hardening flags (no capabilities, no-new-privileges, etc.)
.EXAMPLE
    .\start-container.ps1
    # Starts container with defaults: port 9090, password 'opencodePasscode123456789$'

    .\start-container.ps1 -HostPort 8080 -OpenCodeServerPassword 'mypassword'
    # Custom port and password

#    $env:PROJECTS_DIR='D:\work'; .\start-container.ps1
#    # Mount a different projects directory
#
#.NOTES
#    The default projects directory is auto-detected as the parent of this
#    script's location. For example, if this repository was cloned to:
#        C:\Users\<you>\git\opencode_docker_container\start-container.ps1
#    then `ProjectsDir` will default to:
#        C:\Users\<you>\git
#
#    Override the detected directory with the `-ProjectsDir`
#    parameter or the `PROJECTS_DIR` environment variable to mount a different
#    host folder into `/workspace` inside the container.
#>

[CmdletBinding()]
param(
    [string]$ImageName                = $(if ($env:IMAGE_NAME)        { $env:IMAGE_NAME }        else { 'opencode-web' }),
    [string]$ImageTag                 = $(if ($env:IMAGE_TAG)         { $env:IMAGE_TAG }         else { 'latest' }),
    [string]$ContainerName            = $(if ($env:CONTAINER_NAME)    { $env:CONTAINER_NAME }    else { 'opencode-web' }),
    [int]$HostPort                    = $(if ($env:HOST_PORT)         { [int]$env:HOST_PORT }     else { 9090 }),
    [int]$ContainerPort               = $(if ($env:CONTAINER_PORT)    { [int]$env:CONTAINER_PORT } else { 9090 }),
    [string]$OpenCodeServerPassword   = $(if ($env:OPENCODE_SERVER_PASSWORD) { $env:OPENCODE_SERVER_PASSWORD } else { 'opencodePasscode123456789$' }),
    [string]$ProjectsDir              = $(if ($env:PROJECTS_DIR)      { $env:PROJECTS_DIR }      else { $null }),
    [string]$LogLevel                 = $(if ($env:OPENCODE_LOG_LEVEL) { $env:OPENCODE_LOG_LEVEL } else { 'INFO' }),
    [string]$MemoryLimit              = $(if ($env:MEMORY_LIMIT)      { $env:MEMORY_LIMIT }      else { '30g' }),
    [int]$PidsLimit                   = $(if ($env:PIDS_LIMIT)        { [int]$env:PIDS_LIMIT }    else { 2048 })
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0

# ---- Auto-detect projects directory if not provided ----
if (-not $ProjectsDir) {
    $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $ProjectsDir = Split-Path -Parent $ScriptDir
}

# ---- Normalize Windows path for Docker Desktop ----
# Docker Desktop on Windows accepts both backslash and forward-slash paths,
# but forward slashes are safer when passed as command arguments.
$ProjectsDirForward = $ProjectsDir -replace '\\', '/'

# ---- Validate image exists ----
try {
    $null = docker image inspect "${ImageName}:${ImageTag}" 2>$null
    if ($LASTEXITCODE -ne 0) {
        throw "Image not found"
    }
} catch {
    Write-Error "Docker image '$ImageName`:$ImageTag' not found."
    Write-Host "       Run '.\create-container.ps1' first to build the image." -ForegroundColor Yellow
    exit 1
}

# ---- Stop the existing container first ----
# Stopping lets the wrapper flush its exit diagnostics into 'docker logs'
# before we snapshot them below.
$exists = docker ps -aq -f "name=^$ContainerName$" 2>$null
$running = docker ps -q -f "name=^$ContainerName$" 2>$null
if ($running -and $running.Trim()) {
    Write-Host '==> Stopping existing container: ' -NoNewline
    Write-Host "$ContainerName" -ForegroundColor Yellow
    docker stop "$ContainerName" | Out-Null
}

# ---- Preserve logs from the previous run before removing the container ----
# docker rm discards 'docker logs' and the container state, which is exactly the
# evidence needed to debug a crash. Dump it to ./logs/<timestamp>/ first.
#if ($exists -and $exists.Trim()) {
#    $Stamp   = Get-Date -Format 'yyyyMMdd-HHmmss'
#    $LogDir  = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "logs\$Stamp"
#    New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
#    Write-Host '==> Preserving logs from previous run: ' -NoNewline
#    Write-Host "$LogDir" -ForegroundColor Yellow
#    docker inspect "$ContainerName" 2>$null | Out-File -Encoding utf8 (Join-Path $LogDir 'inspect.json')
    #docker logs "$ContainerName" --timestamps 2>&1 | Out-File -Encoding utf8 (Join-Path $LogDir 'docker-logs.txt')
    #docker cp "${ContainerName}:/home/opencode/.local/share/opencode/log" (Join-Path $LogDir 'opencode-log') 2>$null
#}

# ---- Remove the existing container ----
if ($exists -and $exists.Trim()) {
    Write-Host '==> Removing existing container: ' -NoNewline
    Write-Host "$ContainerName" -ForegroundColor Yellow
    docker rm "$ContainerName" | Out-Null
}

# ---- Build docker run arguments ----
$dockerArgs = @(
    'run', '-d',
    '--name', "$ContainerName",
    '',
    '-p', "${HostPort}:${ContainerPort}",
    '-p', "9091:37851", # second port for agentastic
    '',
    # --- Security hardening & resource limits ---
    '--cap-drop=ALL',
    '--security-opt', 'seccomp=unconfined',
    '--pids-limit', "$PidsLimit",
    '--memory', "$MemoryLimit",
    '--memory-swap', "$MemoryLimit",
    '--ulimit', 'nofile=65536:65536',
    '--restart=no',
    '',
    # --- Log rotation: keep crash output without letting logs grow unbounded ---
    #'--log-driver', 'json-file',
    #'--log-opt', 'max-size=20m',
    #'--log-opt', 'max-file=3',
    #'',
    # --- Writable tmpfs for /tmp (noexec, nosuid prevents execution from tmp) ---
    '--tmpfs', '/tmp:rw,noexec,nosuid,size=10g',
    '',
    # --- Volume mounts ---
    # Projects directory: bind-mount so agents can read/write project files
    '-v', "${ProjectsDirForward}:/workspace:rw",
    '',
    # Named volumes for openweb persistent data (config, auth tokens, cache)
    '-v', "$ContainerName-config:/home/opencode/.config/opencode:rw",
    '-v', "$ContainerName-data:/home/opencode/.local/share/opencode:rw",
    '-v', "$ContainerName-cache:/home/opencode/.npm/_cacache:rw",
    '',
    # --- Environment variables ---
    '-e', "OPENCODE_SERVER_PASSWORD=$OpenCodeServerPassword",
    '-e', "OPENCODE_HOSTNAME=0.0.0.0",
    '-e', "OPENCODE_PORT=$ContainerPort",
    '-e', "OPENCODE_LOG_LEVEL=$LogLevel",
    '',
    "${ImageName}:${ImageTag}"
)

# Remove empty-string elements (used as visual separators)
$dockerArgs = $dockerArgs | Where-Object { $_ -ne '' }

# ---- Start container ----
Write-Host '==> Starting OpenCode web container: ' -NoNewline
Write-Host "$ContainerName" -ForegroundColor Cyan
Write-Host '    Image:  ' -NoNewline
Write-Host "${ImageName}:${ImageTag}" -ForegroundColor Gray
Write-Host '    Port:   ' -NoNewline
Write-Host "${HostPort}:${ContainerPort}" -ForegroundColor Gray
Write-Host '    Mount:  ' -NoNewline
Write-Host "$ProjectsDirForward -> /workspace" -ForegroundColor Gray

& docker @dockerArgs

if ($LASTEXITCODE -ne 0) {
    Write-Error 'Failed to start container. Check Docker Desktop is running.'
    exit 1
}

Write-Host ''
Write-Host '==> OpenCode web service started successfully!' -ForegroundColor Green
Write-Host '    URL:      ' -NoNewline
Write-Host "http://localhost:$HostPort" -ForegroundColor Cyan
Write-Host '    Username: ' -NoNewline
Write-Host 'opencode' -ForegroundColor Gray
Write-Host ''
#Write-Host '    Logs:     ' -NoNewline
#Write-Host "docker logs -f $ContainerName" -ForegroundColor Gray
#Write-Host '    Postmortem: ' -NoNewline
#Write-Host ".\postmortem.ps1" -ForegroundColor Gray
Write-Host '    Stop:     ' -NoNewline
Write-Host "docker stop $ContainerName" -ForegroundColor Gray
Write-Host '    Remove:   ' -NoNewline
Write-Host "docker rm $ContainerName" -ForegroundColor Gray
