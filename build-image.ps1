<#
.SYNOPSIS
Builds or updates a Docker image from the repository Dockerfile.

.DESCRIPTION
Simple helper to build a Docker image using the local Dockerfile. Supports
build args, --no-cache, --pull and non-interactive force rebuilding.

.EXAMPLES

    pwsh .\build-image.ps1 -ImageName "opencode-web" -ImageTag "latest"
    pwsh .\build-image.ps1 -ImageName "myimage" -ImageTag "1.0" -NoCache -Pull

#>

param(
    [Parameter(Position=0)]
    [string]$ImageName = $(if ($env:IMAGE_NAME) { $env:IMAGE_NAME } else { 'opencode-web' }),
    [string]$ImageTag  = $(if ($env:IMAGE_TAG)  { $env:IMAGE_TAG }  else { 'latest' }),

    [string]$Dockerfile = "Dockerfile",

    [string]$Context = ".",

    [string[]]$BuildArg,

    [switch]$NoCache,
    [switch]$Pull,
    [switch]$Quiet,
    [switch]$Force
)

function Write-ErrorAndExit([string]$msg, [int]$code=1) {
    Write-Error $msg
    exit $code
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Write-ErrorAndExit "Docker CLI not found in PATH. Please install Docker or add it to PATH."
}

# Check Docker daemon availability
try {
    docker version --format '{{.Server.Version}}' > $null 2>&1
} catch {
    Write-ErrorAndExit "Docker daemon not reachable. Ensure Docker is running."
}

$imageExists = $false
try {
    $imgId = docker images -q "${ImageName}:${ImageTag}" 2>$null
    if ($imgId) { $imageExists = $true }
} catch {
    # ignore
}

if ($imageExists -and -not $Force) {
    $yn = Read-Host "Image '${ImageName}:${ImageTag}' already exists. Rebuild and replace? (Y/n)"
    if ($yn -match '^[nN]') {
        Write-Host "Aborting - existing image preserved."; exit 0
    }
}

# Build command assembly
$buildCmd = @('docker','build','-t',"${ImageName}:${ImageTag}",'-f',$Dockerfile)

if ($NoCache) { $buildCmd += '--no-cache' }
if ($Pull)    { $buildCmd += '--pull' }
if ($Quiet)   { $buildCmd += '--quiet' }

if ($BuildArg) {
    foreach ($arg in $BuildArg) {
        $buildCmd += '--build-arg'
        $buildCmd += $arg
    }
}

$buildCmd += $Context

Write-Host "Running: $($buildCmd -join ' ')"

try {
    $proc = Start-Process -FilePath $buildCmd[0] -ArgumentList $buildCmd[1..($buildCmd.Length-1)] -NoNewWindow -Wait -PassThru
    if ($proc.ExitCode -ne 0) { Write-ErrorAndExit "Docker build failed with exit code $($proc.ExitCode)", $proc.ExitCode }
} catch {
    Write-ErrorAndExit "Failed to run docker build: $($_.Exception.Message)"
}

Write-Host "Docker image '${ImageName}:${ImageTag}' built successfully." -ForegroundColor Green
