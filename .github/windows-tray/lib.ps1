# Helpers of .github/workflows/windows-tray.yml (dot-sourced by its pwsh steps). CI only; not shipped.
$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = '1'
$Distro = 'Ubuntu-24.04'
$E = 'C:\e2e\evidence'
$Tray = 'C:\tray\Pi Agent Tray.exe'
New-Item -ItemType Directory -Force -Path $E | Out-Null

# The state of one distribution from `wsl.exe --list --verbose` (which does not start or hold it).
function Get-DistroState {
    param([string]$Name = $Distro)
    $lines = & wsl.exe --list --verbose 2>$null
    foreach ($l in $lines) {
        $t = ($l -replace "`0", '').Trim()
        if ($t -match '^\*?\s*(\S+)\s+(\S+)\s+(\d+)$' -and $Matches[1] -eq $Name) { return $Matches[2] }
    }
    return 'Unknown'
}

function Add-Timeline {
    param([string]$Line)
    $s = (Get-Date).ToString('HH:mm:ss') + ' ' + $Line
    Add-Content -Path "$E\keepalive-timeline.txt" -Value $s -Encoding utf8
    Write-Host $s
}

# Seconds until the distribution is in state $Want, or -1 after $Seconds.
function Wait-State {
    param([string]$Want, [int]$Seconds)
    $t0 = Get-Date
    while (((Get-Date) - $t0).TotalSeconds -lt $Seconds) {
        if ((Get-DistroState) -eq $Want) { return [int]((Get-Date) - $t0).TotalSeconds }
        Start-Sleep -Seconds 3
    }
    return -1
}

# Pi Web's /api/home answers 200 from the Windows side (localhost, WSL2's forward). Access from other devices is always
# off on WSL2, so no password; a 403 (Pi Web refusing the Host, native 0.2.30's loopback Hosts only) or a 401 is a fail.
function Test-PiWeb {
    param([string]$Url)
    try {
        $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 -SkipHttpErrorCheck "$Url/api/home"
        return ([int]$r.StatusCode -eq 200)
    } catch { return $false }
}

function Read-TrayState {
    param([string]$Dir)
    try { return (Get-Content -Raw -LiteralPath "$Dir\state.json" | ConvertFrom-Json) } catch { return $null }
}

function Test-Alive {
    param([int]$ProcessId)
    if ($ProcessId -le 0) { return $false }
    return [bool](Get-Process -Id $ProcessId -ErrorAction SilentlyContinue)
}

# Browser processes whose command line carries Pi Web's address (the tray opens it with ShellExecute).
function Get-BrowserWith {
    param([string]$Port)
    @(Get-CimInstance Win32_Process | Where-Object {
        $_.Name -match '^(msedge|chrome|firefox)\.exe$' -and $_.CommandLine -match "(localhost|127\.0\.0\.1):$Port"
    } | Select-Object ProcessId, Name, CommandLine)
}

# A screenshot of the runner's desktop, when the runner has one.
function Save-Screen {
    param([string]$Path)
    try {
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
        $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen($b.Left, $b.Top, 0, 0, $bmp.Size)
        $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
        $g.Dispose(); $bmp.Dispose()
        return $true
    } catch { Write-Host "screenshot not taken: $($_.Exception.Message)"; return $false }
}

# Every wsl.exe on Windows with its command line (which of them hold the distribution).
function Get-WslClients {
    @(Get-CimInstance Win32_Process -Filter "Name = 'wsl.exe'" | Select-Object ProcessId, ParentProcessId, CommandLine)
}

# pi-agent ARGS inside WSL as the test user, in a wsl.exe of its own (as a WSL terminal would, not through the tray).
# ~/pa.sh (written by the workflow) sets the user's systemd bus and runs the kit's pi-agent.
function Invoke-PiAgent {
    $out = & wsl.exe -d $Distro -u piuser --exec /home/piuser/pa.sh @args 2>&1
    $code = $LASTEXITCODE
    Write-Host "pi-agent $($args -join ' '): exit $code"
    $out | ForEach-Object { Write-Host "  $_" }
    return $code
}

# Seconds until the tray's state file passes $Test, or -1 after $Seconds.
function Wait-TrayState {
    param([string]$Dir, [scriptblock]$Test, [int]$Seconds)
    $t0 = Get-Date
    while (((Get-Date) - $t0).TotalSeconds -lt $Seconds) {
        $st = Read-TrayState $Dir
        if ($st -and (& $Test $st)) { return [int]((Get-Date) - $t0).TotalSeconds }
        Start-Sleep -Seconds 2
    }
    return -1
}
