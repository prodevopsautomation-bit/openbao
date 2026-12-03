# Stage 2 validation - Windows PowerShell.
#
# Checks that the four files are present, that Compose can parse them, and
# that the three node configs are internally consistent. It does NOT start the
# cluster; that is Stage 3.
#
# Run it from the directory that holds docker-compose.yml:
#
#   .\scripts\validate.ps1
#
# Exit code 0 means everything passed.

$ErrorActionPreference = 'Continue'
$script:Failures = 0
$script:Warnings = 0

function Write-Result {
    param([string]$Status, [string]$Message)
    switch ($Status) {
        'OK'   { Write-Host "[ OK ] $Message" }
        'FAIL' { Write-Host "[FAIL] $Message"; $script:Failures++ }
        'WARN' { Write-Host "[WARN] $Message"; $script:Warnings++ }
        'INFO' { Write-Host "       $Message" }
    }
}

function Write-Section {
    param([string]$Title)
    Write-Host ""
    Write-Host "== $Title =="
}

# ---------------------------------------------------------------------------
Write-Section "Working directory"

if (-not (Test-Path 'docker-compose.yml')) {
    Write-Result FAIL "docker-compose.yml not found in the current directory."
    Write-Result INFO "Change to the directory that holds docker-compose.yml and run this again."
    exit 1
}
Write-Result OK "Running in $(Get-Location)"

# ---------------------------------------------------------------------------
Write-Section "Tooling"

$dockerCmd = Get-Command docker -ErrorAction SilentlyContinue
if (-not $dockerCmd) {
    Write-Result FAIL "docker is not on PATH. Install Docker Desktop and reopen this terminal."
} else {
    $dockerVersion = (docker version --format '{{.Client.Version}}' 2>$null)
    Write-Result OK "docker client $dockerVersion"

    docker ps 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Result OK "Docker engine is responding"
    } else {
        Write-Result FAIL "Docker engine is not responding. Start Docker Desktop and wait for it to report Running."
    }

    $composeVersion = (docker compose version --short 2>$null)
    if ($composeVersion) {
        Write-Result OK "docker compose $composeVersion"
    } else {
        Write-Result FAIL "'docker compose' is unavailable. You may have the old 'docker-compose' v1; this lab needs Compose v2 or later."
    }
}

# ---------------------------------------------------------------------------
Write-Section "Files"

$required = @(
    'docker-compose.yml',
    'config/bao-1.hcl',
    'config/bao-2.hcl',
    'config/bao-3.hcl'
)
foreach ($f in $required) {
    if (Test-Path $f) { Write-Result OK "$f" }
    else { Write-Result FAIL "$f is missing" }
}

if (Test-Path '.env') {
    Write-Result OK ".env present"
} else {
    Write-Result WARN ".env not present. Defaults from docker-compose.yml will be used. Copy .env.example to .env to pin the image tag."
}

if (Test-Path '.gitignore') {
    Write-Result OK ".gitignore present"
} else {
    Write-Result WARN ".gitignore not present. Copy gitignore.example to .gitignore before Stage 3 writes your unseal keys."
}

# ---------------------------------------------------------------------------
Write-Section "Compose can parse the file"

$config = docker compose config 2>&1
if ($LASTEXITCODE -eq 0) {
    Write-Result OK "docker compose config parsed without error"

    $serviceList = docker compose config --services 2>$null
    $services = @($serviceList | Where-Object { $_ -match '\S' })
    if ($services.Count -eq 3) {
        Write-Result OK "three services defined: $($services -join ', ')"
    } else {
        Write-Result FAIL "expected 3 services, found $($services.Count)"
    }

    # The anchor must have been merged into every service. If a '<<:' line were
    # missing, that service would have no image at all. Asking Compose for the
    # resolved image list is the reliable way to check: counting text in the
    # full config output also matches the x-bao-common block itself.
    $imageList = docker compose config --images 2>$null
    $images = @($imageList | Where-Object { $_ -match 'openbao/openbao' })
    if ($images.Count -eq 3) {
        Write-Result OK "the x-bao-common anchor merged into all three services ($($images[0]))"
    } else {
        Write-Result FAIL "$($images.Count) of 3 services resolved to an OpenBao image. Check the '<<: *bao-common' lines."
    }
} else {
    Write-Result FAIL "docker compose config failed:"
    $config | ForEach-Object { Write-Result INFO $_ }
}

# ---------------------------------------------------------------------------
Write-Section "Node configuration consistency"

$nodes = @('bao-1', 'bao-2', 'bao-3')
foreach ($n in $nodes) {
    $path = "config/$n.hcl"
    if (-not (Test-Path $path)) { continue }
    $text = Get-Content $path -Raw

    # node_id must match the file it is in.
    if ($text -match 'node_id\s*=\s*"([^"]+)"') {
        if ($Matches[1] -eq $n) {
            Write-Result OK "$n : node_id is $($Matches[1])"
        } else {
            Write-Result FAIL "$n : node_id is '$($Matches[1])' but the file is $n.hcl. Each node_id must be unique and match its node."
        }
    } else {
        Write-Result FAIL "$n : no node_id found"
    }

    # retry_join must name the other two nodes and must not name itself.
    $joins = ([regex]::Matches($text, 'leader_api_addr\s*=\s*"http://([^:]+):8200"')) |
             ForEach-Object { $_.Groups[1].Value }
    $expected = $nodes | Where-Object { $_ -ne $n }
    if (($joins | Sort-Object) -join ',' -eq ($expected | Sort-Object) -join ',') {
        Write-Result OK "$n : retry_join points at $($joins -join ' and ')"
    } else {
        Write-Result FAIL "$n : retry_join is [$($joins -join ', ')], expected [$($expected -join ', ')]"
    }
    if ($joins -contains $n) {
        Write-Result FAIL "$n : retry_join lists itself. A node must list only its peers."
    }

    # mlock was removed in OpenBao 2.0.0 and disable_mlock is obsolete.
    # "= false" refuses to start; "= true" is accepted and ignored; absent is
    # correct. Strip comments first so the explanatory notes in the file do not
    # trigger a match.
    $code = ($text -split "`n" | ForEach-Object { $_ -replace '(//|#).*$', '' }) -join "`n"
    if ($code -match 'disable_mlock\s*=\s*false') {
        Write-Result FAIL "$n : disable_mlock = false. OpenBao 2.0.0+ refuses to start with this. Delete the line."
    } elseif ($code -match 'disable_mlock\s*=\s*true') {
        Write-Result WARN "$n : disable_mlock = true is obsolete since OpenBao 2.0.0. Harmless, but delete it."
    } else {
        Write-Result OK "$n : no disable_mlock line (correct for OpenBao 2.0.0+)"
    }

    # The storage path must be the one the image pre-owns. Read the actual
    # value out of the comment-stripped text rather than looking for the
    # string anywhere in the file - the comments mention the correct path, so
    # a presence test would pass even after the setting itself was changed.
    $pathMatch = [regex]::Match($code, 'path\s*=\s*"([^"]*)"')
    if (-not $pathMatch.Success) {
        Write-Result FAIL "$n : no storage path set. The storage block needs path = ""/openbao/file""."
    } elseif ($pathMatch.Groups[1].Value -eq '/openbao/file') {
        Write-Result OK "$n : storage path is /openbao/file"
    } else {
        Write-Result FAIL "$n : storage path is '$($pathMatch.Groups[1].Value)', expected /openbao/file. A named volume on any other path is created root-owned and the server cannot write to it."
    }
}

# ---------------------------------------------------------------------------
Write-Section "Host ports"

$ports = @(8200, 8210, 8220)
if (Test-Path '.env') {
    $envText = Get-Content '.env' -Raw
    $found = @()
    foreach ($key in @('BAO_1_PORT', 'BAO_2_PORT', 'BAO_3_PORT')) {
        if ($envText -match "(?m)^\s*$key\s*=\s*(\d+)") { $found += [int]$Matches[1] }
    }
    if ($found.Count -eq 3) { $ports = $found }
}

foreach ($p in $ports) {
    $inUse = Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue
    if ($inUse) {
        Write-Result WARN "port $p is already in use. Change it in .env before Stage 3, or stop whatever holds it."
    } else {
        Write-Result OK "port $p is free"
    }
}

# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "-----------------------------------------------------------"
if ($script:Failures -eq 0 -and $script:Warnings -eq 0) {
    Write-Host "Stage 2 complete. All checks passed."
} elseif ($script:Failures -eq 0) {
    Write-Host "Stage 2 complete. $($script:Warnings) warning(s) - read them, but nothing is broken."
} else {
    Write-Host "$($script:Failures) check(s) failed, $($script:Warnings) warning(s)."
    Write-Host "See 06-troubleshooting.md for each message."
}
Write-Host "Nothing has been started. Stage 3 runs 'docker compose up -d'."
Write-Host "-----------------------------------------------------------"

exit $script:Failures
