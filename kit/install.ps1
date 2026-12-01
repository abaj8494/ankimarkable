# ankimarkable installer for Windows 10/11 (uses the ssh and scp built into Windows).
#
# Double-click install.bat, or from PowerShell in the unzipped kit folder:
#   powershell -ExecutionPolicy Bypass -File install.ps1             # asks for the tablet address
#   powershell -ExecutionPolicy Bypass -File install.ps1 -DryRun     # only checks; changes nothing
#   powershell -ExecutionPolicy Bypass -File install.ps1 -Ip 192.168.1.20
#
# Needs: developer mode on the tablet, xovi + AppLoad installed. ssh asks for
# the tablet's root password (Settings > General > Help > About > Copyrights
# and licenses), a few times. Safe to run again: an upgrade keeps your
# collection and login.
param([string]$Ip = "", [switch]$DryRun)
# "Continue": in Windows PowerShell 5.1, "Stop" turns any ssh stderr line (such as
# a known-hosts notice) into a fatal error. Results are checked explicitly.
$ErrorActionPreference = "Continue"
Set-Location -LiteralPath $PSScriptRoot
# Send UTF-8 without a BOM to ssh, so a password with non-ASCII characters survives.
$OutputEncoding = New-Object System.Text.UTF8Encoding $false

$XoviUrl = "https://github.com/asivery/xovi"
$AppLoadUrl = "https://github.com/asivery/rm-appload"
$Stage = "/home/root/.ankimarkable-install"

function Stop-Install($msg) { Write-Host ""; Write-Host "Stopped: $msg" -ForegroundColor Red; exit 1 }
function Ask($question, $default) {
  $a = Read-Host $question
  if ([string]::IsNullOrWhiteSpace($a)) { $a = $default }
  return $a -match '^[Yy]'
}

if (-not (Get-Command ssh -ErrorAction SilentlyContinue) -or -not (Get-Command scp -ErrorAction SilentlyContinue)) {
  Stop-Install "Windows' SSH client isn't installed. Open Settings > Apps > Optional features, add 'OpenSSH Client', then run this again."
}

# -- the kit --------------------------------------------------------------------
foreach ($f in "anki\ankimarkable", "anki\icon.png", "anki\external.manifest.json", "mathpng\mathpng", "microtex-res", "install-device.sh") {
  if (-not (Test-Path -LiteralPath $f)) { Stop-Install "'$f' is missing. Run this from inside the unzipped ankimarkable folder." }
}
if ((Get-Content -Raw "anki\external.manifest.json") -match '"aspectRatio":\s*"auto"') {
  $Kit = "reMarkable Paper Pro Move"; $WantHost = "imx93-chiappa"
} else {
  $Kit = "reMarkable Paper Pro"; $WantHost = "imx8mm-ferrari"
}
$Sha = (Get-FileHash -Algorithm SHA256 "anki\ankimarkable").Hash.ToLower()

Write-Host "ankimarkable installer - this kit is for the $Kit."
if (-not $Ip) {
  $Ip = Read-Host "Tablet address [10.11.99.1 = USB cable]"
  if (-not $Ip) { $Ip = "10.11.99.1" }
}
$SshOpts = @("-o", "ConnectTimeout=10", "-o", "StrictHostKeyChecking=accept-new")
$Target = "root@$Ip"

# -- checks (read-only, plus clearing an old half-finished copy) -----------------
Write-Host "Connecting to $Target (type the tablet's password when asked)..."
$clean = if ($DryRun) { "" } else { "rm -rf $Stage;" }
$pre = "$clean echo host=`$(cat /etc/hostname); " +
  "[ -f /home/root/xovi/start ] && echo xovi=1; " +
  "{ [ -f /home/root/xovi/extensions.d/appload.so ] || [ -d /home/root/xovi/exthome/appload ]; } && echo appload=1; " +
  "[ -d /home/root/xovi/exthome/appload/anki ] && echo installed=1; " +
  "[ -s /home/root/.ankimarkable/ankiweb.txt ] && echo creds=1; " +
  "[ -f /home/root/.ankimarkable/collection.anki2 ] && echo collection=1; " +
  "pidof ankimarkable >/dev/null 2>&1 && echo running=1; echo ok=1"
$errFile = New-TemporaryFile
$out = @(& ssh @SshOpts $Target $pre 2> $errFile.FullName)
$err = [string](Get-Content -Raw $errFile.FullName); Remove-Item $errFile.FullName
if (-not ($out -contains "ok=1")) {
  if ($err -match "IDENTIFICATION HAS CHANGED") {
    Stop-Install "the tablet's SSH key changed (normal after a factory reset or some updates). Run: ssh-keygen -R $Ip  then run the installer again."
  } elseif ($err -match "Permission denied") {
    Stop-Install "the password was not accepted. It's on the tablet under Settings > General > Help > About > Copyrights and licenses."
  } else {
    Stop-Install "couldn't reach the tablet at $Ip. Check that it is on and unlocked, the USB cable is plugged in (or both are on the same Wi-Fi if you used a Wi-Fi address), and developer mode is on.`n($err)"
  }
}
function Has($k) { return $out -contains "$k=1" }
$HostName = (($out | Where-Object { $_ -like "host=*" }) -replace '^host=', '')

if ($HostName -ne $WantHost) {
  switch ($HostName) {
    "imx8mm-ferrari" { Stop-Install "that tablet is a reMarkable Paper Pro, but this kit is for the $Kit. Download the Paper Pro kit instead." }
    "imx93-chiappa"  { Stop-Install "that tablet is a reMarkable Paper Pro Move, but this kit is for the $Kit. Download the Move kit instead." }
    default          { Stop-Install "that device ('$HostName') isn't a reMarkable Paper Pro or Paper Pro Move." }
  }
}
if (-not (Has "xovi"))    { Stop-Install "xovi isn't installed on the tablet. Install it first (free): $XoviUrl - then run this again." }
if (-not (Has "appload")) { Stop-Install "AppLoad isn't installed on the tablet. Install it first (free): $AppLoadUrl - then run this again." }

Write-Host "Tablet OK: $Kit, xovi and AppLoad found."
if (Has "installed")  { Write-Host "ankimarkable is already installed; this will update it." }
if (Has "collection") { Write-Host "Your collection stays as it is." }
if (Has "creds")      { Write-Host "Your AnkiWeb login is already saved on the tablet; it stays as it is." }

if ($DryRun) {
  Write-Host ""
  Write-Host "Dry run: nothing was changed. Without -DryRun the installer would:"
  Write-Host "  - copy the app to /home/root/xovi/exthome/appload/anki/"
  Write-Host "  - copy the maths helper and fonts to /home/root/.ankimarkable/"
  if (-not (Has "creds"))  { Write-Host "  - ask for your AnkiWeb email and password and save them on the tablet" }
  if (Has "running")       { Write-Host "  - ask to close ankimarkable, which is open on the tablet" }
  exit 0
}

if (-not (Ask "Install now? [Y/n]" "y")) { Stop-Install "nothing was changed." }

$StopApp = 0
if (Has "running") {
  if (-not (Ask "ankimarkable is open on the tablet. Close it now? [Y/n]" "y")) {
    Stop-Install "close ankimarkable on the tablet, then run this again. Nothing was changed."
  }
  $StopApp = 1
}

$User = ""; $Pass = ""
if (-not (Has "creds")) {
  Write-Host ""
  Write-Host "Your AnkiWeb login goes only to the tablet (not saved on this computer)."
  $User = Read-Host "AnkiWeb email (leave empty to add it later)"
  if ($User) {
    $sec = Read-Host "AnkiWeb password (not shown)" -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    $Pass = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
  }
}

$Qmd = 0
if (Test-Path -LiteralPath "screenOrientation.qmd") {
  Write-Host ""
  Write-Host "Optional: a small plugin lets the pen follow the tablet when it's turned upside down."
  Write-Host "It needs the tablet's interface restarted once (about 20 seconds)."
  if (Ask "Install the orientation plugin too? [y/N]" "n") { $Qmd = 1 }
}

# -- copy and install -------------------------------------------------------------
# Gather the files in one local folder so a single scp creates the staging folder.
Write-Host ""
Write-Host "Copying files to the tablet (password again)..."
$local = Join-Path ([IO.Path]::GetTempPath()) ("ankimarkable-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $local -ErrorAction Stop | Out-Null
try {
  Copy-Item -Recurse -LiteralPath "anki", "mathpng", "microtex-res", "install-device.sh" -Destination $local -ErrorAction Stop
  if ($Qmd -eq 1) { Copy-Item -LiteralPath "screenOrientation.qmd" -Destination $local -ErrorAction Stop }
  & scp -q -r @SshOpts $local "${Target}:$Stage"
  if ($LASTEXITCODE -ne 0) { Stop-Install "copying to the tablet failed partway. Nothing on the tablet was replaced; run the installer again." }
} finally {
  Remove-Item -Recurse -Force -LiteralPath $local -ErrorAction SilentlyContinue
}

Write-Host "Installing (password once more)..."
$result = @("$User`n$Pass`n" | & ssh @SshOpts $Target "sh $Stage/install-device.sh $Stage $WantHost $Sha $StopApp $Qmd" 2>&1)
$Pass = ""; $User = ""
$result | Where-Object { $_ -ne "INSTALLED" } | ForEach-Object { Write-Host $_ }
if (-not ($result -contains "INSTALLED")) {
  Stop-Install "the install didn't finish (see above). Your collection wasn't touched; run the installer again."
}

Write-Host ""
Write-Host "Installed." -ForegroundColor Green
if ($Qmd -eq 1) {
  if (Ask "Restart the tablet's interface now to turn on the orientation plugin? [Y/n]" "y") {
    & ssh @SshOpts $Target "systemctl reset-failed xochitl; bash /home/root/xovi/start"
    Write-Host "Restarted. Give the tablet about 20 seconds."
  } else {
    Write-Host "The plugin turns on the next time xovi starts."
  }
}
Write-Host "On the tablet: open the AppLoad menu (tap Reload if Anki isn't listed yet), open Anki and tap Sync."
