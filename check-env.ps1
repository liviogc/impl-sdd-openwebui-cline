param(
    [switch]$CheckContainerMount
)

$ErrorActionPreference = "Continue"

function Write-Status {
    param([string]$Label, [string]$Status, [string]$Detail = "")
    $color = switch ($Status) {
        "OK"      { "Green" }
        "WARN"    { "Yellow" }
        "MISSING" { "Red" }
        default   { "White" }
    }
    $padded = $Label.PadRight(28)
    if ($Detail) {
        Write-Host ("[{0,-7}] {1} -> {2}" -f $Status, $padded, $Detail) -ForegroundColor $color
    } else {
        Write-Host ("[{0,-7}] {1}" -f $Status, $padded) -ForegroundColor $color
    }
}

Write-Host "=== SDD Local AI Environment Check (Windows) ===" -ForegroundColor Cyan

# 1. Environment Variables & Directories
Write-Host "`n1. Environment Variables & Paths" -ForegroundColor White
$projectsDir = $env:SDD_PROJECTS_DIR
$infraDir    = if ($env:SDD_INFRA_DIR) { $env:SDD_INFRA_DIR } else { $PSScriptRoot }

if ($env:SDD_PROJECTS_DIR) {
    if (Test-Path $projectsDir) {
        Write-Status "SDD_PROJECTS_DIR" "OK" $projectsDir
    } else {
        Write-Status "SDD_PROJECTS_DIR" "WARN" "$projectsDir (defined, folder not created yet)"
    }
} else {
    Write-Status "SDD_PROJECTS_DIR" "MISSING" "Not set. Run: [Environment]::SetEnvironmentVariable('SDD_PROJECTS_DIR', 'C:\Projetos\SDD-projects', 'User')"
}

if ($env:SDD_INFRA_DIR) {
    if (Test-Path $infraDir) {
        Write-Status "SDD_INFRA_DIR" "OK" $infraDir
    } else {
        Write-Status "SDD_INFRA_DIR" "WARN" "$infraDir (defined, folder not found)"
    }
} else {
    Write-Status "SDD_INFRA_DIR" "WARN" "Not set (falling back to $PSScriptRoot)"
}

# Check scaffolding scripts & templates
$psScript = Join-Path $infraDir "new-service.ps1"
if (Test-Path $psScript) {
    Write-Status "new-service.ps1" "OK" $psScript
} else {
    Write-Status "new-service.ps1" "MISSING" "Expected at $psScript"
}

if ($projectsDir -and (Test-Path (Join-Path $projectsDir "_shared-contracts"))) {
    Write-Status "_shared-contracts" "OK" (Join-Path $projectsDir "_shared-contracts")
} else {
    Write-Status "_shared-contracts" "WARN" "Will be created automatically on first new-service.ps1 run"
}

# 2. Core CLIs (Git, OpenSpec, VS Code, Container Runtime)
Write-Host "`n2. Core Tooling & CLIs" -ForegroundColor White
$coreTools = @(
    @{ Name = "git";      Args = "--version" },
    @{ Name = "node";     Args = "--version" },
    @{ Name = "npm";      Args = "--version" },
    @{ Name = "openspec"; Args = "--version" },
    @{ Name = "code";     Args = "--version" }
)

foreach ($tool in $coreTools) {
    $cmd = Get-Command $tool.Name -ErrorAction SilentlyContinue
    if ($cmd) {
        $ver = (& $tool.Name $tool.Args 2>$null | Select-Object -First 1)
        Write-Status $tool.Name "OK" "$ver"
    } else {
        Write-Status $tool.Name "MISSING" "Not found in PATH"
    }
}

# Container runtime (Podman or Docker)
$runtime = $null
if (Get-Command podman -ErrorAction SilentlyContinue) {
    $runtime = "podman"
    $ver = (podman --version 2>$null | Select-Object -First 1)
    Write-Status "podman" "OK" "$ver"
}
if (Get-Command docker -ErrorAction SilentlyContinue) {
    if (-not $runtime) { $runtime = "docker" }
    $ver = (docker --version 2>$null | Select-Object -First 1)
    Write-Status "docker" "OK" "$ver"
}
if (-not $runtime) {
    Write-Status "container-runtime" "MISSING" "Neither podman nor docker found in PATH"
}

# 3. Language Toolchains
Write-Host "`n3. Language Toolchains (Optional per Stack)" -ForegroundColor White
$langTools = @(
    @{ Label = "C# (.NET SDK)"; Cmd = "dotnet"; Args = "--version" },
    @{ Label = "Rust (cargo)";  Cmd = "cargo";  Args = "--version" },
    @{ Label = "Java (java)";   Cmd = "java";   Args = "-version"  },
    @{ Label = "Maven (mvn)";   Cmd = "mvn";    Args = "--version" },
    @{ Label = "Python";        Cmd = "python"; Args = "--version" },
    @{ Label = "Pytest";        Cmd = "pytest"; Args = "--version" }
)

foreach ($lt in $langTools) {
    $cmd = Get-Command $lt.Cmd -ErrorAction SilentlyContinue
    if ($cmd) {
        $ver = (& $lt.Cmd $lt.Args 2>&1 | Select-Object -First 1)
        Write-Status $lt.Label "OK" "$ver"
    } else {
        Write-Status $lt.Label "WARN" "Not installed (needed only if using this stack)"
    }
}

# 4. Optional Open Terminal Container Mount Verification
if ($CheckContainerMount -and $runtime) {
    Write-Host "`n4. Open Terminal Container Mount (/workspace)" -ForegroundColor White
    $containers = (& $runtime ps --format "{{.Names}}" 2>$null)
    $otContainer = $containers | Where-Object { $_ -match "terminal" } | Select-Object -First 1
    if ($otContainer) {
        $lsOut = (& $runtime exec $otContainer ls -la /workspace 2>$null)
        if ($LASTEXITCODE -eq 0) {
            Write-Status "Container ($otContainer)" "OK" "/workspace is mounted and accessible"
        } else {
            Write-Status "Container ($otContainer)" "MISSING" "Running, but /workspace is not accessible"
        }
    } else {
        Write-Status "Open Terminal" "WARN" "No running container matching '*terminal*' found"
    }
}

Write-Host "`nCheck complete." -ForegroundColor Cyan
