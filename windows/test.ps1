# Checks the built app the way a person would use it. Needs WFUV.exe from build.ps1. Leaves the
# running app closed, but does point wfuv-menubar:// links at this folder.
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
function Check($what, $ok) { if (-not $ok) { throw "FAILED: $what" }; Write-Host "ok: $what" }

# --- Updater, against a pretend GitHub on this machine ---
$site = Join-Path $env:TEMP "wfuv-update-test"
Remove-Item $site -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory "$site\files" | Out-Null
.\smoke.ps1 -Version 2.0.0; Move-Item Smoke.exe "$site\files\WFUV.exe"
.\smoke.ps1 -Version 1.0.0; Move-Item Smoke.exe "$site\Smoke.exe"
$hash = (Get-FileHash "$site\files\WFUV.exe").Hash.ToLower()
$base = "http://127.0.0.1:8907/files/"
function Feed($tag, $digest, $url = "${base}WFUV.exe") {
    $mac = @{ tag_name = "v9.0.0"; draft = $false; prerelease = $false; assets = @(@{ name = "WFUV-Menu-Bar.dmg"; digest = "x"; browser_download_url = "x" }) }
    $win = @{ tag_name = $tag; draft = $false; prerelease = $false; assets = @(@{ name = "WFUV.exe"; digest = $digest; browser_download_url = $url }) }
    ConvertTo-Json @($mac, $win) -Depth 5 | Set-Content "$site\feed.json" -Encoding ASCII
}
function Version { [Reflection.AssemblyName]::GetAssemblyName("$site\Smoke.exe").Version.ToString(3) }
$env:WFUV_TEST_FEED = "http://127.0.0.1:8907/feed.json"; $env:WFUV_TEST_SOURCE = $base
$server = Start-Process python -ArgumentList "-m http.server 8907 --bind 127.0.0.1 --directory `"$site`"" -PassThru -WindowStyle Hidden
try {
    Feed "windows-v1.0.0" "sha256:$hash"
    foreach ($i in 1..20) { try { Invoke-WebRequest $env:WFUV_TEST_FEED -UseBasicParsing | Out-Null; break } catch { Start-Sleep -Milliseconds 500 } }
    Check "same version and a newer Mac release are both ignored" ((& "$site\Smoke.exe" --update) -eq "No update")
    Feed "windows-v2.0.0" "sha256:$('0' * 64)"
    Check "a download with the wrong hash is refused" ((& "$site\Smoke.exe" --update) -like "Refused: *didn't match*" -and (Version) -eq "1.0.0")
    Feed "windows-v3.0.0" "sha256:$hash"
    Check "a file that isn't the tagged version is refused" ((& "$site\Smoke.exe" --update) -like "Refused: *didn't match*" -and (Version) -eq "1.0.0")
    Feed "windows-v2.0.0" "sha256:$hash" "http://localhost:8907/files/WFUV.exe"
    Check "a download from another address is refused" ((& "$site\Smoke.exe" --update) -like "Refused: *didn't match*" -and (Version) -eq "1.0.0")
    Feed "windows-v2.0.0" "sha256:$hash"
    Check "a good update replaces the running app" ((& "$site\Smoke.exe" --update) -eq "Updated to 2.0.0" -and (Version) -eq "2.0.0")
    Check "the updated app runs" ((& "$site\Smoke.exe" --update) -eq "No update")
} finally { Stop-Process $server -ErrorAction SilentlyContinue }

# --- The real app ---
$exe = (Resolve-Path WFUV.exe).Path
function Find($id) {
    $where = New-Object Windows.Automation.AndCondition(
        (New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ProcessIdProperty, $app.Id)),
        (New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::AutomationIdProperty, $id)))
    foreach ($i in 1..20) {
        $found = [Windows.Automation.AutomationElement]::RootElement.FindFirst("Descendants", $where)
        if ($found) { return $found }
        Start-Sleep -Milliseconds 500
    }
}
function Copies { @(Get-Process WFUV -ErrorAction SilentlyContinue).Count }
Set-Content "WFUV.exe.old" "left over from an update"
$app = Start-Process $exe -PassThru
try {
    Check "the player opens, stopped" ((Find "Play").Current.Name -like "*Play live*")
    Check "it registers for wfuv-menubar links" ((Get-ItemProperty "HKCU:\Software\Classes\wfuv-menubar\shell\open\command").'(default)' -eq "`"$exe`" `"%1`"")
    Start-Sleep 2
    Check "it removes the previous version" (-not (Test-Path "WFUV.exe.old"))
    $id = "0123456789abcdef0123456789abcdef"
    Start-Process "wfuv-menubar://connect?client=$id"
    foreach ($i in 1..30) {
        $value = (Find "Client").GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).Current.Value
        if ($value -eq $id) { break }
        Start-Sleep -Milliseconds 500
    }
    Check "an invite link fills in the Client ID (found '$value')" ($value -eq $id)
    Start-Sleep 2
    Check "only one copy is running" ((Copies) -eq 1)

    # Sign in with a made-up Client ID, then send back a made-up code the way Spotify would.
    (Find "Connect").GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
    $state = $null
    foreach ($i in 1..30) {
        $line = (Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match "accounts\.spotify\.com/authorize" } | Select-Object -First 1).CommandLine
        if ($line -match "redirect_uri=wfuv-menubar%3A%2F%2Fcallback.*&state=([\w-]+)") { $state = $Matches[1]; break }
        Start-Sleep -Milliseconds 500
    }
    Check "sign-in opens the browser with the shared redirect" ($state -ne $null)
    Start-Process "wfuv-menubar://callback?code=fake&state=wrong"
    Start-Sleep 3
    Check "a reply with the wrong state is ignored" ((Find "Notice").Current.Name -like "Finish signing in*")
    Start-Process "wfuv-menubar://callback?code=fake&state=$state"
    foreach ($i in 1..30) { $notice = (Find "Notice").Current.Name; if ($notice -notlike "Finish signing in*") { break }; Start-Sleep -Milliseconds 500 }
    Check "the matching reply reaches Spotify, which rejects the made-up code ($notice)" ($notice -like "Spotify sign-in failed*")
    Check "the app is still running" (-not $app.HasExited)
} finally { Stop-Process $app -ErrorAction SilentlyContinue }
