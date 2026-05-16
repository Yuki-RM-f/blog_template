param(
    [int]$Port = 5000,
    [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSCommandPath
$runtimeDir = Join-Path $projectRoot 'server\.runtime'
$stdoutLog = Join-Path $runtimeDir 'personal-site.out.log'
$stderrLog = Join-Path $runtimeDir 'personal-site.err.log'
$pidFile = Join-Path $runtimeDir 'personal-site.pid'
$healthUrl = "http://127.0.0.1:$Port/api/health"
$siteUrl = "http://127.0.0.1:$Port/"

function Get-PythonCommand {
    $venvPython = Join-Path $projectRoot '.venv\Scripts\python.exe'
    if (Test-Path $venvPython) {
        return @{
            FilePath = $venvPython
            Arguments = @('server/app.py')
        }
    }

    $pythonCommand = Get-Command python -ErrorAction SilentlyContinue
    if ($pythonCommand) {
        return @{
            FilePath = $pythonCommand.Source
            Arguments = @('server/app.py')
        }
    }

    $pyCommand = Get-Command py -ErrorAction SilentlyContinue
    if ($pyCommand) {
        return @{
            FilePath = $pyCommand.Source
            Arguments = @('-3', 'server/app.py')
        }
    }

    throw 'No Python runtime found. Create .venv first or ensure python/py is available in PATH.'
}

function Test-SiteHealth {
    param(
        [string]$Url
    )

    try {
        $response = Invoke-RestMethod -Uri $Url -Method Get -TimeoutSec 2
        return $response.status -eq 'ok'
    } catch {
        return $false
    }
}

function Test-SiteHomepage {
    param(
        [string]$Url
    )

    try {
        $client = New-Object System.Net.WebClient
        $html = $client.DownloadString($Url)
        return $html -like '*Personal Website Template*'
    } catch {
        return $false
    }
}

function Wait-SiteHealth {
    param(
        [string]$Url,
        [int]$Attempts = 20
    )

    for ($attempt = 0; $attempt -lt $Attempts; $attempt += 1) {
        if (Test-SiteHealth -Url $Url) {
            return $true
        }

        Start-Sleep -Milliseconds 500
    }

    return $false
}

if (-not (Test-Path $runtimeDir)) {
    New-Item -ItemType Directory -Path $runtimeDir | Out-Null
}

if (Test-SiteHealth -Url $healthUrl) {
    if (-not (Test-SiteHomepage -Url $siteUrl)) {
        throw "Port $Port is already serving another app. Stop that process or run this script with a different -Port."
    }

    Write-Host "Personal site service is already running: $siteUrl"
    if (-not $NoBrowser) {
        Start-Process $siteUrl | Out-Null
    }
    return
}

$python = Get-PythonCommand

$originalPort = $env:PORT
$originalDebug = $env:FLASK_DEBUG

try {
    $env:PORT = "$Port"
    if (-not $env:FLASK_DEBUG) {
        $env:FLASK_DEBUG = 'false'
    }

    $process = Start-Process -FilePath $python.FilePath `
        -ArgumentList $python.Arguments `
        -WorkingDirectory $projectRoot `
        -RedirectStandardOutput $stdoutLog `
        -RedirectStandardError $stderrLog `
        -PassThru

    Set-Content -Path $pidFile -Value $process.Id -Encoding ascii
} finally {
    $env:PORT = $originalPort
    $env:FLASK_DEBUG = $originalDebug
}

if (-not (Wait-SiteHealth -Url $healthUrl)) {
    throw "Personal site service failed to start. Check logs: $stdoutLog and $stderrLog"
}

if (-not (Test-SiteHomepage -Url $siteUrl)) {
    throw "Personal site service started but did not serve this template homepage. Check logs: $stdoutLog and $stderrLog"
}

Write-Host "Personal site service started: $siteUrl"
Write-Host "Logs: $stdoutLog"

if (-not $NoBrowser) {
    Start-Process $siteUrl | Out-Null
}
