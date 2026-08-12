#Requires -Version 5.1
<#
.SYNOPSIS
    Starts the OpenCode web container with security hardening.
.DESCRIPTION
    Creates and starts a Docker container from the opencode-web image.
    Mounts your projects directory to /workspace, maps port 4096,
    and applies security-hardening flags (no capabilities, no-new-privileges, etc.)
.EXAMPLE
    .\start-container.ps1
    # Starts container with defaults: port 4096, password 'opencodePasscode123456789$'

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
    [int]$HostPort                    = $(if ($env:HOST_PORT)         { [int]$env:HOST_PORT }     else { 4096 }),
    [int]$ContainerPort               = $(if ($env:CONTAINER_PORT)    { [int]$env:CONTAINER_PORT } else { 4096 }),
    [string]$OpenCodeServerPassword   = $(if ($env:OPENCODE_SERVER_PASSWORD) { $env:OPENCODE_SERVER_PASSWORD } else { 'opencodePasscode123456789$' }),
    [string]$ProjectsDir              = $(if ($env:PROJECTS_DIR)      { $env:PROJECTS_DIR }      else { $null })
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

# ---- Stop & remove existing container ----
$running = docker ps -q -f "name=^$ContainerName$" 2>$null
if ($running -and $running.Trim()) {
    Write-Host '==> Stopping existing container: ' -NoNewline
    Write-Host "$ContainerName" -ForegroundColor Yellow
    docker stop "$ContainerName" | Out-Null
}

$exists = docker ps -aq -f "name=^$ContainerName$" 2>$null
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
    '',
    # --- Security hardening ---
    '--security-opt', 'no-new-privileges:true',
    '--cap-drop=ALL',
    '--pids-limit=200',
    '--memory=4g',
    '--ulimit', 'nofile=65536:65536',
    '--restart=no',
    '',
    # --- Writable tmpfs for /tmp (noexec, nosuid prevents execution from tmp) ---
    '--tmpfs', '/tmp:rw,noexec,nosuid,size=200m',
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
    '-e', "OPENCODE_LOG_LEVEL=INFO",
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
Write-Host '    Logs:     ' -NoNewline
Write-Host "docker logs -f $ContainerName" -ForegroundColor Gray
Write-Host '    Stop:     ' -NoNewline
Write-Host "docker stop $ContainerName" -ForegroundColor Gray
Write-Host '    Remove:   ' -NoNewline
Write-Host "docker rm $ContainerName" -ForegroundColor Gray
