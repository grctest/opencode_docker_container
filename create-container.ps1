#Requires -Version 5.1
<#
.SYNOPSIS
    Builds the OpenCode Docker image.
.DESCRIPTION
    Builds a Docker image from the Dockerfile in this directory.
    The image is based on node:latest and has openweb installed.
.EXAMPLE
    .\create-container.ps1
    # Builds image 'opencode-web:latest'

    .\create-container.ps1 -ImageTag v1.0
    # Builds image 'opencode-web:v1.0'

    $env:USER_ID = "1001"; $env:GROUP_ID = "1001"; .\create-container.ps1
    # Builds with specific UID/GID for file permission matching
#>

[CmdletBinding()]
param(
    [string]$ImageName = $(if ($env:IMAGE_NAME) { $env:IMAGE_NAME } else { 'opencode-web' }),
    [string]$ImageTag  = $(if ($env:IMAGE_TAG)  { $env:IMAGE_TAG }  else { 'latest' }),
    [int]$UserId      = $(if ($env:USER_ID)   { [int]$env:USER_ID }   else { 1001 }),
    [int]$GroupId     = $(if ($env:GROUP_ID)  { [int]$env:GROUP_ID }  else { 1001 })
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

Write-Host '==> Building Docker image: ' -NoNewline
Write-Host "$ImageName`:$ImageTag" -ForegroundColor Cyan
Write-Host '    Context: ' -NoNewline
Write-Host "$ScriptDir" -ForegroundColor Gray

docker build `
    --build-arg "USER_ID=$UserId" `
    --build-arg "GROUP_ID=$GroupId" `
    -t "$ImageName`:$ImageTag" `
    "$ScriptDir"

if ($LASTEXITCODE -ne 0) {
    Write-Error 'Docker build failed.'
    exit 1
}

Write-Host ''
Write-Host '==> Image built successfully: ' -NoNewline
Write-Host "$ImageName`:$ImageTag" -ForegroundColor Green
Write-Host "    Run '.\start-container.ps1' to start the container."
