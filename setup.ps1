# iTrade - set up a new VPS. Double-click START.bat (it runs this as administrator).
# First asks everything, then works alone. Safe to run again: it never changes settings or
# terminals that already exist; a second run only adds terminals.
param(
    [string]$Base    = "C:\iTrade",
    [string]$Mt5Root = "C:\MT5",
    [string]$RepoUrl = "https://github.com/uttkarshpratap/iTrade-VPS-Setup.git",
    [switch]$NoStart                       # for tests: no startup shortcut, no dashboard start
)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"   # downloads are much faster without the progress bar
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$OutputEncoding = New-Object System.Text.UTF8Encoding $false

$App       = Join-Path $Base "app"
$Settings  = Join-Path $Base "local\settings.json"
$Template  = Join-Path $Mt5Root "template"
$Terminals = Join-Path $Mt5Root "terminals"
$PythonUrl = "https://www.python.org/ftp/python/3.12.10/python-3.12.10-amd64.exe"
$Mt5Url    = "https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe"

function Write-Step($t) { Write-Host ""; Write-Host "== $t" -ForegroundColor Cyan }
function Write-Good($t) { Write-Host "   $t" -ForegroundColor Green }

# Ask until the answer matches. An empty answer gives $Default (or is refused when there is none).
function Read-Answer([string]$Text, [string]$Pattern, [string]$Help, $Default = $null) {
    while ($true) {
        $v = ([string](Read-Host $Text)).Trim()
        if ($v -eq "" -and $null -ne $Default) { return $Default }
        if ($v -match $Pattern) { return $v }
        Write-Host "   $Help" -ForegroundColor Yellow
    }
}

function ConvertTo-Plain($Secure) { (New-Object System.Net.NetworkCredential("", $Secure)).Password }

function Update-Path {
    $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
}

# A real Python 3.8+, not the Microsoft Store placeholder
function Find-Python {
    foreach ($c in @(Get-Command python -All -CommandType Application -ErrorAction SilentlyContinue)) {
        if ($c.Source -like "*\WindowsApps\*") { continue }
        $v = & $c.Source -c "import sys; print(int(sys.version_info >= (3, 8)))"
        if ($v -eq "1") { return $c.Source }
    }
    return $null
}

# Download from the maker's own site and check the digital signature before anything runs
function Get-Installer([string]$Url, [string]$Name, [string]$Signer) {
    $dir = Join-Path $env:TEMP ("itrade-setup-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $dir | Out-Null
    $f = Join-Path $dir $Name
    Write-Host "   downloading $Name ..."
    Invoke-WebRequest -Uri $Url -OutFile $f -UseBasicParsing
    $sig = Get-AuthenticodeSignature $f
    if ($sig.Status -ne "Valid" -or $sig.SignerCertificate.Subject -notmatch $Signer) {
        throw "$Name does not have a valid signature. It was not started."
    }
    return $f
}

function Get-PublicIp {
    $ip = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object IPAddress |
        Where-Object { $_ -notmatch '^(10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.)' } |
        Select-Object -First 1
    return [string]$ip
}

function Get-TerminalNames {
    if (-not (Test-Path $Terminals)) { return @() }
    @(Get-ChildItem $Terminals -Directory | Where-Object Name -match '^MT5-\d{4}$' | ForEach-Object Name)
}

# ------------------------------------------------------------------ 1. questions
Write-Host ""
Write-Host "  iTrade - new VPS setup" -ForegroundColor White
Write-Host "  Answer the questions. After that everything runs by itself."
Write-Host ""

$have = @(Get-TerminalNames)
$isNew = -not (Test-Path $Settings)
$a = @{}
if ($isNew) {
    Write-Host "Every VPS needs its OWN number. Do not use the number of another VPS:" -ForegroundColor Yellow
    Write-Host "it would write over that VPS in the Google Sheet." -ForegroundColor Yellow
    $a.vps_id = (Read-Answer "VPS ID (for example 0002)" '^(?!0+$)0?\d{1,3}$' "A number from 0001 to 0999.").PadLeft(4, '0')
    $found = Get-PublicIp
    $hint = if ($found) { "Enter = $found" } else { "Enter = leave empty" }
    $a.vps_ip = Read-Answer "VPS IP ($hint)" '^\d{1,3}(\.\d{1,3}){3}$' "It looks like 203.0.113.10" $found
} else {
    $id = (Get-Content $Settings -Raw | ConvertFrom-Json).vps_id
    Write-Host "This VPS is already set up as VPS $id. Its settings stay as they are; you can add terminals." -ForegroundColor Yellow
    $a.vps_id = $id
}
$count = [int](Read-Answer "How many MT5 terminals in total? (now: $($have.Count))" '^([1-9]\d?|100)$' "A number from 1 to 100.")

if ($isNew) {
    while ($true) {
        $p1 = ConvertTo-Plain (Read-Host "New dashboard password, 8 characters or more (nothing is shown while you type)" -AsSecureString)
        if ($p1.Length -lt 8) { Write-Host "   Too short." -ForegroundColor Yellow; continue }
        $p2 = ConvertTo-Plain (Read-Host "Same password again" -AsSecureString)
        if ($p1 -cne $p2) { Write-Host "   Not the same. Try again." -ForegroundColor Yellow; continue }
        break
    }
    $a.password = $p1
    Write-Host ""
    Write-Host "Optional. Press Enter to skip; you can add these later in the dashboard Settings."
    $a.tg_token = Read-Answer "Telegram bot token (use a separate bot for each VPS)" '^\d{5,15}:[A-Za-z0-9_-]{30,60}$' "It looks like 1234567890:AAH..." ""
    $a.tg_chat = ""
    if ($a.tg_token) { $a.tg_chat = Read-Answer "Telegram chat ID" '^-?\d{3,20}$' "Numbers only." "" }
    $a.sheet_url = Read-Answer "Google Sheet web app URL (same as your other VPS)" '^https://script\.google\.com/.+/exec$' "It starts with https://script.google.com/ and ends with /exec" ""
    $a.sheet_key = ""
    if ($a.sheet_url) { $a.sheet_key = Read-Answer "Google Sheet secret key" '^[A-Za-z0-9]{20,100}$' "Letters and numbers only, 20 or more." }
}

$new = @(1..$count | ForEach-Object { "MT5-{0:D4}" -f $_ } | Where-Object { $have -notcontains $_ })
$port = 8000 + [int]$a.vps_id
Write-Host ""
Write-Host "VPS ID:        $($a.vps_id)   (dashboard http://127.0.0.1:$port)"
if ($isNew) {
    Write-Host "VPS IP:        $($a.vps_ip)"
    Write-Host "Telegram:      $(if ($a.tg_token) { 'yes' } else { 'later' })"
    Write-Host "Google Sheet:  $(if ($a.sheet_url) { 'yes' } else { 'later' })"
}
Write-Host "New terminals: $(if ($new) { "$($new.Count)  ($($new[0]) to $($new[-1]))" } else { 'none' })"
if ((Read-Answer "Start? (y/n)" '^[yYnN]$' "Type y or n.") -notmatch '^[yY]$') { Write-Host "Stopped. Nothing was changed."; exit }

# ------------------------------------------------------------------ 2. Python and Git
Write-Step "Python"
$py = Find-Python
if (-not $py) {
    $f = Get-Installer $PythonUrl "python-setup.exe" "Python Software Foundation"
    Start-Process $f -ArgumentList "/quiet InstallAllUsers=1 PrependPath=1 Include_test=0" -Wait
    Update-Path
    $py = Find-Python
    if (-not $py) { throw "Python was not installed. Install it from python.org (tick 'Add to PATH'), then run START.bat again." }
}
Write-Good $py
& $py -m pip install --quiet --disable-pip-version-check truststore
if ($LASTEXITCODE -ne 0) { Write-Warning "The small 'truststore' package was not installed. Only needed if Telegram shows a certificate error." }

Write-Step "Git"
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    $rel = Invoke-RestMethod "https://api.github.com/repos/git-for-windows/git/releases/latest" -UseBasicParsing
    $url = $rel.assets | Where-Object name -match '^Git-[\d.]+-64-bit\.exe$' | Select-Object -First 1 -ExpandProperty browser_download_url
    if (-not $url) { throw "Git download not found. Install it from git-scm.com, then run START.bat again." }
    $f = Get-Installer $url "git-setup.exe" "Johannes Schindelin"
    Start-Process $f -ArgumentList "/VERYSILENT /NORESTART /SUPPRESSMSGBOXES" -Wait
    Update-Path
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "Git was not installed. Install it from git-scm.com, then run START.bat again." }
}
Write-Good "ready"

# ------------------------------------------------------------------ 3. iTrade code + settings
Write-Step "iTrade program"
New-Item -ItemType Directory -Force $Base, $Terminals | Out-Null
# the dashboard runs without administrator rights: give this Windows user full access to both folders
foreach ($d in $Base, $Mt5Root) {
    icacls $d /grant "$([Security.Principal.WindowsIdentity]::GetCurrent().Name):(OI)(CI)F" /Q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Cannot set the access rights of $d" }
}
if (Test-Path (Join-Path $App ".git")) {
    git -C $App pull --ff-only
    if ($LASTEXITCODE -ne 0) { throw "git pull failed in $App" }
} else {
    if (Test-Path $App) { throw "$App exists but is not from GitHub. Rename it, then run START.bat again." }
    Write-Host "   If a GitHub window opens, sign in with your GitHub account."
    git clone --quiet $RepoUrl $App
    if ($LASTEXITCODE -ne 0) { throw "Download from GitHub failed. Check the sign-in, then run START.bat again." }
}
$safe = $App.Replace("\", "/")
if (@(git config --global --get-all safe.directory) -notcontains $safe) { git config --global --add safe.directory $safe }
Write-Good $App

if ($isNew) {
    $a.terminals_root = $Terminals
    $a.metaeditor = Join-Path $Template "MetaEditor64.exe"
    ($a | ConvertTo-Json -Compress) | & $py (Join-Path $PSScriptRoot "configure.py") $App
    if ($LASTEXITCODE -ne 0) { throw "The settings were not saved." }
    $a.password = $null; $p1 = $null; $p2 = $null
}

# ------------------------------------------------------------------ 4. MT5
if ($new) {
    Write-Step "MetaTrader 5"
    $exe = Join-Path $Template "terminal64.exe"
    $editor = Join-Path $Template "MetaEditor64.exe"
    if (-not (Test-Path $exe)) {
        $f = Get-Installer $Mt5Url "mt5setup.exe" "MetaQuotes"
        $setup = Start-Process $f -ArgumentList "/auto /path:`"$Template`"" -PassThru
        Write-Host "   installing (a few minutes) ..."
        $end = (Get-Date).AddMinutes(10)
        while ((Get-Date) -lt $end -and -not ($setup.HasExited -and (Test-Path $exe) -and (Test-Path $editor))) { Start-Sleep 2 }
        Start-Sleep 5
        # the installer opens the terminal it installed: close only that one
        Get-Process terminal64, MetaEditor64 -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -like "$Template\*" } | Stop-Process -Force
        Start-Sleep 2
    }
    if (-not (Test-Path $exe) -or -not (Test-Path $editor)) {
        throw "MT5 is not in $Template. Install MT5 yourself, copy its whole folder to $Template, then run START.bat again."
    }
    $size = (Get-ChildItem $Template -Recurse -File | Measure-Object Length -Sum).Sum
    $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($Terminals))).AvailableFreeSpace
    if ($free -lt $size * $new.Count + 2GB) {
        throw ("Not enough disk space: {0:N1} GB needed, {1:N1} GB free." -f (($size * $new.Count + 2GB) / 1GB), ($free / 1GB))
    }
    foreach ($t in $new) {
        # logins, price history and logs are never copied. A half copy keeps the .part name and is finished next time.
        $part = Join-Path $Terminals "$t.part"
        robocopy $Template $part /E /XD Bases logs Tester /XF accounts.dat common.ini /NFL /NDL /NJH /NJS /NP | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "Copy of $t failed (robocopy $LASTEXITCODE)" }
        Rename-Item $part $t
        Write-Good $t
    }

    Write-Step "iTrade EA"
    & (Join-Path $App "tools\build_ea.ps1") -MetaEditor $editor
    & (Join-Path $App "tools\install_ea.ps1") -Terminals $new -TerminalsRoot $Terminals
}

# ------------------------------------------------------------------ 5. start with Windows
if (-not $NoStart) {
    Write-Step "Dashboard"
    $lnk = Join-Path ([Environment]::GetFolderPath("Startup")) "iTrade Dashboard.lnk"
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $s.TargetPath = "powershell.exe"
    $s.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$App\tools\start_dashboard.ps1`""
    $s.WorkingDirectory = $App
    $s.WindowStyle = 7
    $s.Save()
    if (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue) {
        Write-Good "already running"
    } else {
        explorer.exe $lnk                  # through Explorer = without administrator rights, like a normal start
        for ($i = 0; $i -lt 30 -and -not (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue); $i++) { Start-Sleep 1 }
    }
    if (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue) {
        Write-Good "running. It also starts when you sign in to Windows."
        Start-Process "http://127.0.0.1:$port"
    } else {
        Write-Warning "The dashboard did not start. Double-click 'iTrade Dashboard' in the Startup folder and read the message."
    }
}

Write-Host ""
Write-Host "DONE - VPS $($a.vps_id)" -ForegroundColor Green
Write-Host @"

Still to do by hand:
  1. Dashboard > Accounts: Start a terminal. Always start it there, not from its folder.
  2. In that MT5: File > Login to Trade Account.
  3. Tools > Options > Expert Advisors: tick 'Allow algorithmic trading'.
  4. Navigator > Expert Advisors > iTrade: drag iTrade onto ONE chart.
  5. When all are done: set the roles (Accounts) and make the groups (Copy groups).
"@
