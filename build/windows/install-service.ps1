# ============================================
#  StockTV - Windows Service installieren
#
#  Das Skript erhoeht die Rechte automatisch, falls es nicht
#  als Administrator gestartet wurde.
#
#  Falls die ExecutionPolicy das Starten verhindert:
#    powershell.exe -ExecutionPolicy Bypass -File .\install-service.ps1
#
#  Erstinstallation (lokales ZIP oder Skript-Verzeichnis):
#    .\install-service.ps1
#
#  Automatisch neueste Version von GitHub laden:
#    .\install-service.ps1 -Download
#
#  Mit Kiosk-Modus (Browser startet bei Anmeldung automatisch):
#    .\install-service.ps1 -Download -Kiosk
#
#  Kiosk mit zweiter, gespiegelter Anzeige (zwei Bildschirme, Modus "Erweitern"):
#    .\install-service.ps1 -Download -Kiosk -DualDisplay
#
#  Eigener bzw. zufaelliger Schluessel fuer die REST-Schnittstelle (Port 8098):
#    .\install-service.ps1 -Download -ApiKey "eigener-schluessel"
#    .\install-service.ps1 -Download -GenerateApiKey
#
#  Deinstallieren:
#    .\install-service.ps1 -Uninstall
# ============================================

param(
    [string]$SourceDir   = "",          # Quellverzeichnis (Standard: Skript-Verzeichnis)
    [string]$InstallDir  = "C:\StockTV",
    [string]$ServiceName = "StockTV",
    [int]$Port           = 8080,
    [string]$KioskUser     = "stocktv-kiosk",
    [string]$KioskPassword = "stocktv",
    [switch]$Download,                  # Neueste Version von GitHub Releases laden
    [switch]$Kiosk,                     # Kiosk-Modus: Browser bei Anmeldung automatisch starten
    [switch]$DualDisplay,               # Kiosk auf zwei Bildschirmen (zweite Anzeige gespiegelt)

    # Schluessel der REST-Schnittstelle. Vorbelegt, damit alle Geraete gleich eingerichtet
    # sind und niemand pro Geraet einen Wert nachhalten muss (wie bei StockTvKiosk).
    # Der Preis dafuer: wer ihn von einem Geraet kennt, kommt auf alle. Er ist eine Huerde
    # gegen versehentliche Zugriffe, kein Geraeteschutz. Pro Geraet aendern geht mit
    # -GenerateApiKey, mit -ApiKey oder spaeter ueber POST /api/v1/config/api-key.
    # Wird nur in eine NEUE Geraete-Konfiguration geschrieben - eine vorhandene behaelt ihren.
    [string]$ApiKey      = "Secret4StockTV?",
    [switch]$GenerateApiKey,            # Statt des vorbelegten einen zufaelligen Schluessel erzeugen

    [switch]$Uninstall
)

$REPO            = "Trawacho/StockTV"
$REST_API_PORT   = 8098
$ASSET_NAME      = "stocktv-windows-x64.zip"
$KIOSK_TASK      = "StockTV Kiosk"
$KIOSK_SENTINEL  = Join-Path $InstallDir ".kiosk"
$KIOSK_SCRIPT    = Join-Path $InstallDir "start-kiosk.ps1"

# Die Dual-Variante wird bei -DualDisplay ueber start-kiosk.ps1 kopiert, damit
# Portersetzung und Scheduled Task unveraendert weiterfunktionieren.
$KIOSK_SCRIPT_DUAL   = Join-Path $InstallDir "start-kiosk-dual.ps1"
$KIOSK_SENTINEL_DUAL = Join-Path $InstallDir ".kiosk-dual"

$ErrorActionPreference = "Stop"

# ============================================
#  GitHub-Download (optional)
# ============================================

if ($Download) {
    Write-Host "Suche neueste Version auf GitHub..."

    $headers  = @{ "User-Agent" = "install-service.ps1" }
    $release  = Invoke-RestMethod -Uri "https://api.github.com/repos/$REPO/releases/latest" -Headers $headers
    $asset    = $release.assets | Where-Object { $_.name -eq $ASSET_NAME }

    if (-not $asset) {
        Write-Error "Kein Asset '$ASSET_NAME' im Release $($release.tag_name) gefunden."
        exit 1
    }

    Write-Host "Gefunden: $($release.tag_name)"

    $TempRoot = Join-Path $env:TEMP ("stocktv_install_" + [System.Guid]::NewGuid().ToString("N"))
    New-Item $TempRoot -ItemType Directory -Force | Out-Null

    $ZipPath  = Join-Path $TempRoot $ASSET_NAME
    $AppPath  = Join-Path $TempRoot "app"

    Write-Host "Lade $ASSET_NAME herunter..."
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $ZipPath -UseBasicParsing

    Write-Host "Entpacke..."
    Expand-Archive -Path $ZipPath -DestinationPath $AppPath -Force

    $SourceDir = $AppPath
    Write-Host ""
}

# Adminrechte pruefen - bei Bedarf selbst neu starten (elevated)
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Keine Administratorrechte - starte mit erhoehten Rechten neu..."
    $argList = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    foreach ($key in $PSBoundParameters.Keys) {
        $val = $PSBoundParameters[$key]
        if ($val -is [switch]) {
            if ($val.IsPresent) { $argList += " -$key" }
        } else {
            $argList += " -$key `"$val`""
        }
    }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    exit
}

# ============================================
#  Deinstallieren
# ============================================

if ($Uninstall) {
    Write-Host "Deinstalliere Dienst '$ServiceName'..."
    $svc = Get-Service $ServiceName -ErrorAction SilentlyContinue
    if ($svc) {
        if ($svc.Status -eq "Running") { Stop-Service $ServiceName -Force }
        sc.exe delete $ServiceName
        Write-Host "Dienst geloescht."
    } else {
        Write-Host "Dienst '$ServiceName' nicht gefunden - nichts zu tun."
    }

    foreach ($n in @("StockTV Web UI","StockTV REST-API","StockTV NetMQ REP","StockTV NetMQ PUB","StockTV mDNS")) {
        Remove-NetFirewallRule -DisplayName $n -ErrorAction SilentlyContinue
    }
    Write-Host "Firewall-Regeln entfernt."

    $task = Get-ScheduledTask -TaskName $KIOSK_TASK -ErrorAction SilentlyContinue
    if ($task) {
        Unregister-ScheduledTask -TaskName $KIOSK_TASK -Confirm:$false
        Write-Host "Kiosk-Task geloescht."
    }

    if (Test-Path $KIOSK_SENTINEL)      { Remove-Item $KIOSK_SENTINEL -Force }
    if (Test-Path $KIOSK_SENTINEL_DUAL) { Remove-Item $KIOSK_SENTINEL_DUAL -Force }

    $winlogon = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
    Set-ItemProperty -Path $winlogon -Name "AutoAdminLogon" -Value "0" -Type String -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path $winlogon -Name "DefaultPassword" -ErrorAction SilentlyContinue
    Write-Host "Autologin deaktiviert."

    Write-Host "Hinweis: Kiosk-Benutzer '$KioskUser' wurde nicht geloescht. Manuell entfernen: Remove-LocalUser -Name '$KioskUser'"

    exit 0
}

# ============================================
#  Installieren / Aktualisieren
# ============================================

if (-not $SourceDir) { $SourceDir = $PSScriptRoot }

# Quelle pruefen, bevor irgendetwas angefasst wird: Liegt das Skript allein (z.B. in C:\),
# waere $SourceDir ein beliebiges Verzeichnis und Copy-Item wuerde es komplett kopieren.
if (-not (Test-Path (Join-Path $SourceDir "StockTvBlazor.exe"))) {
    Write-Host ""
    Write-Host "FEHLER: In '$SourceDir' liegt keine StockTvBlazor.exe - das ist kein StockTV-Installationspaket." -ForegroundColor Red
    Write-Host "  Entweder das Skript mit -Download starten (laedt das aktuelle Release von GitHub):"
    Write-Host "    .\install-service.ps1 -Download -Kiosk"
    Write-Host "  oder das Paket stocktv-windows-x64.zip entpacken und das Skript aus dem entpackten Ordner starten."
    exit 1
}

$exe = Join-Path $InstallDir "StockTvBlazor.exe"

# Sentinel pruefen: Kiosk war beim Erstinstall aktiviert -> immer neu einrichten
$kioskWasConfigured = Test-Path $KIOSK_SENTINEL
if ($kioskWasConfigured) { $Kiosk = $true }

# Dual-Sentinel gewinnt: einmal auf zwei Bildschirme eingerichtet, bleibt es dabei
# (sonst wuerde ein normales Update die zweite Anzeige stillschweigend entfernen).
# Zurueck auf einen Bildschirm geht ausdruecklich mit -DualDisplay:$false.
if ((Test-Path $KIOSK_SENTINEL_DUAL) -and -not $PSBoundParameters.ContainsKey("DualDisplay")) {
    $Kiosk = $true
    $DualDisplay = $true
}

if (-not $Kiosk) {
    $answer = Read-Host "Kiosk-Modus aktivieren? [J/n]"
    if ($answer -eq "" -or $answer -match "^[JjYy]") { $Kiosk = $true }
}

# Nur beim Ersteinrichten fragen; nachtraeglich umstellen per -DualDisplay
if ($Kiosk -and -not $DualDisplay -and -not $kioskWasConfigured) {
    $answer = Read-Host "Zweiten Bildschirm fuer die gegenueberliegende Bahnseite nutzen? [j/N]"
    if ($answer -match "^[JjYy]") { $DualDisplay = $true }
}

Write-Host "=========================================="
Write-Host "   StockTV Windows Service Setup"
Write-Host "   Quelle:  $SourceDir"
Write-Host "   Ziel:    $InstallDir"
Write-Host "   Port:    $Port"
if ($Kiosk) {
    if ($DualDisplay) { Write-Host "   Kiosk:   ja (zwei Bildschirme)" }
    else              { Write-Host "   Kiosk:   ja" }
}
Write-Host "==========================================`n"

# Dienst stoppen und auf vollstaendiges Beenden warten (mind. 30 Sek.)
$existingSvc = Get-Service $ServiceName -ErrorAction SilentlyContinue
if ($existingSvc -and $existingSvc.Status -eq "Running") {
    Write-Host "Stoppe laufenden Dienst (warte mind. 30 Sek.)..."
    Stop-Service $ServiceName -Force
    $minWait = 30
    $timeout  = 60
    $elapsed  = 0
    while ($elapsed -lt $timeout) {
        Start-Sleep -Seconds 1
        $elapsed++
        if ((Get-Service $ServiceName).Status -eq "Stopped" -and $elapsed -ge $minWait) { break }
    }
    if ((Get-Service $ServiceName).Status -ne "Stopped") {
        Write-Warning "Dienst nach $timeout Sekunden noch nicht gestoppt - Dateien koennen gesperrt sein."
    } else {
        Write-Host "Dienst gestoppt (nach $elapsed Sek.)."
    }
}

# Zielverzeichnis anlegen und Dateien kopieren
Write-Host "Kopiere Dateien nach $InstallDir ..."
if (-not (Test-Path $InstallDir)) {
    New-Item $InstallDir -ItemType Directory -Force | Out-Null
}
if ((Resolve-Path $SourceDir).Path.TrimEnd('\') -ine (Resolve-Path $InstallDir).Path.TrimEnd('\')) {
    Copy-Item -Path "$SourceDir\*" -Destination $InstallDir -Recurse -Force
} else {
    Write-Host "Quelle und Ziel sind identisch - Kopieren entfaellt."
}

# Unterverzeichnisse anlegen
foreach ($sub in @("_config", "_logs")) {
    $path = Join-Path $InstallDir $sub
    if (-not (Test-Path $path)) { New-Item $path -ItemType Directory -Force | Out-Null }
}

# Geraete-Konfiguration mit API-Schluessel anlegen. Ohne Schluessel startet die
# REST-Schnittstelle nicht (sie lauscht auf 0.0.0.0). Nur wenn es noch keine Datei gibt:
# eine vorhandene behaelt ihren Schluessel, auch einen ueber die Schnittstelle gewechselten.
$deviceConfig   = Join-Path $InstallDir "_config\stocktv.device.json"
$legacyConfig   = Join-Path $InstallDir "_config\stocktv.config.json"
$apiKeyWritten  = $false
$apiKeyGenerated = $false

if (Test-Path $deviceConfig) {
    Write-Host "Geraete-Konfiguration vorhanden - der API-Schluessel bleibt unveraendert."
} else {
    if ($GenerateApiKey -or -not $ApiKey) {
        # Ueber Create() und die Instanzmethode: das statische GetBytes(int) gibt es erst
        # ab .NET 6, dieses Skript laeuft ueblicherweise in Windows PowerShell 5.1.
        $bytes = New-Object byte[] 24
        $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
        $ApiKey = [Convert]::ToBase64String($bytes)
        $apiKeyGenerated = $true
    }

    # Eine fruehere Einzeldatei teilt StockTV beim Start zwar selbst auf - aber nur, solange
    # es keine Geraetedatei gibt. Die hier angelegte verhindert das, deshalb die beiden
    # Geraete-Werte daraus selbst uebernehmen. Alles andere liest StockTV weiter aus der Datei.
    $fileLogging = $true
    $network     = $true
    if (Test-Path $legacyConfig) {
        try {
            $legacy = Get-Content $legacyConfig -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($null -ne $legacy.General.FileLoggingEnabled) { $fileLogging = [bool]$legacy.General.FileLoggingEnabled }
            if ($null -ne $legacy.Network.Enabled)            { $network     = [bool]$legacy.Network.Enabled }
            Write-Host "  Protokollierung und Netzwerk aus der bisherigen Konfiguration uebernommen."
        } catch {
            Write-Warning "Bisherige Konfiguration nicht lesbar - Protokollierung und Netzwerk mit Standardwerten."
        }
    }

    $device = [ordered]@{
        FileLoggingEnabled = $fileLogging
        Network            = [ordered]@{ Enabled = $network }
        RestApi            = [ordered]@{
            Enabled        = $true
            BindAddress    = "0.0.0.0"
            Port           = $REST_API_PORT
            ApiKey         = $ApiKey
            ApiKeyHeader   = "X-Api-Key"
            SwaggerEnabled = $true
            SwaggerRoute   = "swagger"
        }
    }

    # Ohne BOM und ueber .NET geschrieben: Set-Content -Encoding UTF8 setzt in PowerShell 5.1
    # immer ein BOM.
    $json = $device | ConvertTo-Json -Depth 5
    [System.IO.File]::WriteAllText($deviceConfig, $json, (New-Object System.Text.UTF8Encoding($false)))

    # Sofort gegenlesen: eine kaputte Datei fiele sonst erst beim Start auf, und dort nur als
    # Geraet ohne Fernsteuerung.
    $null = Get-Content $deviceConfig -Raw | ConvertFrom-Json
    $apiKeyWritten = $true
    Write-Host "Geraete-Konfiguration mit API-Schluessel angelegt: $deviceConfig"
}

# Dienst anlegen (nur beim ersten Mal)
if (-not (Get-Service $ServiceName -ErrorAction SilentlyContinue)) {
    Write-Host "Installiere Windows-Dienst '$ServiceName'..."
    New-Service `
        -Name $ServiceName `
        -BinaryPathName $exe `
        -DisplayName "StockTV Punkteanzeige" `
        -Description "StockTV Blazor Server - Punkteanzeigesystem fuer den Stocksport" `
        -StartupType Automatic

    # Umgebungsvariablen setzen
    $regPath = "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName"
    New-ItemProperty -Path $regPath -Name "Environment" `
        -PropertyType MultiString `
        -Value @(
            "ASPNETCORE_URLS=http://+:$Port",
            "ASPNETCORE_ENVIRONMENT=Production"
        ) -Force | Out-Null

    Write-Host "Dienst '$ServiceName' installiert."
} else {
    Write-Host "Dienst '$ServiceName' bereits vorhanden - wird nur aktualisiert."
}

# Firewall-Regeln anlegen / aktualisieren
Write-Host "Konfiguriere Firewall-Regeln..."
$fwRules = @(
    @{ Name = "StockTV Web UI";    Port = $Port; Protocol = "TCP" },
    @{ Name = "StockTV REST-API";  Port = $REST_API_PORT; Protocol = "TCP" },
    @{ Name = "StockTV NetMQ REP"; Port = 4747;  Protocol = "TCP" },
    @{ Name = "StockTV NetMQ PUB"; Port = 4748;  Protocol = "TCP" },
    @{ Name = "StockTV mDNS";      Port = 5353;  Protocol = "UDP" }
)
foreach ($rule in $fwRules) {
    Remove-NetFirewallRule -DisplayName $rule.Name -ErrorAction SilentlyContinue
    New-NetFirewallRule `
        -DisplayName $rule.Name `
        -Direction Inbound `
        -Protocol $rule.Protocol `
        -LocalPort $rule.Port `
        -Action Allow | Out-Null
}
Write-Host "Firewall-Regeln gesetzt (TCP $Port, $REST_API_PORT, 4747, 4748 / UDP 5353)."

# Dienst starten
Write-Host "Starte Dienst..."
Start-Service $ServiceName
Start-Sleep -Seconds 2
$status = (Get-Service $ServiceName).Status

# ============================================
#  Kiosk-Modus einrichten / pruefen
# ============================================

if ($Kiosk) {
    Write-Host "`nKiosk-Modus wird eingerichtet..."

    # Bei zwei Bildschirmen die Dual-Variante ueber start-kiosk.ps1 legen. Alles
    # Weitere (Portersetzung, Scheduled Task) arbeitet dann unveraendert damit.
    if ($DualDisplay) {
        if (-not (Test-Path $KIOSK_SCRIPT_DUAL)) {
            Write-Error "start-kiosk-dual.ps1 nicht gefunden in $InstallDir"
            exit 1
        }
        Copy-Item -Path $KIOSK_SCRIPT_DUAL -Destination $KIOSK_SCRIPT -Force
        Write-Host "  Dual-Display-Variante uebernommen (start-kiosk-dual.ps1)."
    }

    # Port-Platzhalter in start-kiosk.ps1 ersetzen
    if (-not (Test-Path $KIOSK_SCRIPT)) {
        Write-Error "start-kiosk.ps1 nicht gefunden in $InstallDir"
        exit 1
    }
    $content = Get-Content -Path $KIOSK_SCRIPT -Raw -Encoding UTF8
    $content = $content -replace '__PORT__', $Port
    Set-Content -Path $KIOSK_SCRIPT -Value $content -Encoding UTF8
    Write-Host "  start-kiosk.ps1 konfiguriert (Port: $Port)."

    # Lokalen Kiosk-Benutzer anlegen
    $secPass = ConvertTo-SecureString $KioskPassword -AsPlainText -Force
    $existingUser = Get-LocalUser -Name $KioskUser -ErrorAction SilentlyContinue
    if (-not $existingUser) {
        New-LocalUser -Name $KioskUser `
            -Password $secPass `
            -FullName "StockTV Kiosk" `
            -Description "StockTV Kiosk Benutzer" `
            -PasswordNeverExpires `
            -UserMayNotChangePassword | Out-Null
        Write-Host "  Benutzer '$KioskUser' angelegt."
    } else {
        Set-LocalUser -Name $KioskUser -Password $secPass
        Write-Host "  Benutzer '$KioskUser' vorhanden - Passwort aktualisiert."
    }

    # Autologin in Registry einrichten
    $plainPass = $KioskPassword

    $winlogon = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
    Set-ItemProperty -Path $winlogon -Name "AutoAdminLogon"    -Value "1"               -Type String
    Set-ItemProperty -Path $winlogon -Name "DefaultUserName"   -Value $KioskUser        -Type String
    Set-ItemProperty -Path $winlogon -Name "DefaultPassword"   -Value $plainPass        -Type String
    Set-ItemProperty -Path $winlogon -Name "DefaultDomainName" -Value $env:COMPUTERNAME -Type String
    Write-Host "  Autologin fuer '$KioskUser' konfiguriert."

    # Energieoptionen: Display und Standby dauerhaft deaktivieren
    powercfg /change monitor-timeout-ac 0
    powercfg /change monitor-timeout-dc 0
    powercfg /change standby-timeout-ac 0
    powercfg /change standby-timeout-dc 0
    powercfg /change hibernate-timeout-ac 0
    powercfg /change hibernate-timeout-dc 0
    Write-Host "  Energieoptionen konfiguriert (kein Standby, kein Display-Timeout)."

    # Windows-Meldungen systemweit unterdrucken
    # Sperrbildschirm deaktivieren
    $p = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization"
    if (-not (Test-Path $p)) { New-Item -Path $p -Force | Out-Null }
    Set-ItemProperty -Path $p -Name "NoLockScreen" -Value 1 -Type DWord

    # Erste-Anmeldung-Animation deaktivieren
    Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" `
        -Name "EnableFirstLogonAnimation" -Value 0 -Type DWord

    # OOBE-Datenschutz-Assistent deaktivieren (erscheint sonst beim ersten Login eines neuen Benutzers)
    $p = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\OOBE"
    if (-not (Test-Path $p)) { New-Item -Path $p -Force | Out-Null }
    Set-ItemProperty -Path $p -Name "DisablePrivacyExperience" -Value 1 -Type DWord

    # OneDrive-Einrichtungsassistent deaktivieren
    $p = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive"
    if (-not (Test-Path $p)) { New-Item -Path $p -Force | Out-Null }
    Set-ItemProperty -Path $p -Name "DisableFileSyncNGSC" -Value 1 -Type DWord

    # Windows Update: kein automatischer Neustart bei angemeldeten Benutzern
    $p = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
    if (-not (Test-Path $p)) { New-Item -Path $p -Force | Out-Null }
    Set-ItemProperty -Path $p -Name "NoAutoRebootWithLoggedOnUsers" -Value 1 -Type DWord

    # Windows Error Reporting deaktivieren
    Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting" `
        -Name "Disabled" -Value 1 -Type DWord

    # Defender Security Center Benachrichtigungen deaktivieren
    $p = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Notifications"
    if (-not (Test-Path $p)) { New-Item -Path $p -Force | Out-Null }
    Set-ItemProperty -Path $p -Name "DisableNotifications" -Value 1 -Type DWord

    Write-Host "  Windows-Systemmeldungen deaktiviert."

    # Scheduled Task anlegen / aktualisieren (laeuft fuer alle Benutzer der Gruppe Users)
    $action = New-ScheduledTaskAction `
        -Execute "powershell.exe" `
        -Argument "-NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$KIOSK_SCRIPT`""

    $trigger = New-ScheduledTaskTrigger -AtLogOn

    $settings = New-ScheduledTaskSettingsSet `
        -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -MultipleInstances IgnoreNew

    $principal = New-ScheduledTaskPrincipal `
        -GroupId "BUILTIN\Users" `
        -RunLevel Limited

    Register-ScheduledTask `
        -TaskName $KIOSK_TASK `
        -Action $action `
        -Trigger $trigger `
        -Principal $principal `
        -Settings $settings `
        -Force | Out-Null

    Write-Host "  Scheduled Task '$KIOSK_TASK' registriert."

    # Sentinel anlegen (merkt sich Kiosk und Ein-/Zwei-Bildschirm-Variante)
    New-Item -Path $KIOSK_SENTINEL -ItemType File -Force | Out-Null
    if ($DualDisplay) {
        New-Item -Path $KIOSK_SENTINEL_DUAL -ItemType File -Force | Out-Null
    } elseif (Test-Path $KIOSK_SENTINEL_DUAL) {
        Remove-Item $KIOSK_SENTINEL_DUAL -Force
    }

    Write-Host "  Kiosk-Modus eingerichtet."
    Write-Host "  Neustart erforderlich, damit Autologin aktiv wird."
}

# ============================================
#  Zusammenfassung
# ============================================

Write-Host "`n=========================================="
Write-Host "  Dienst '$ServiceName': $status"
Write-Host ""
Write-Host "  Web-UI:  http://localhost:$Port"
Write-Host "  REST:    http://$($env:COMPUTERNAME):$REST_API_PORT/swagger"
if ($apiKeyWritten) {
    Write-Host ""
    Write-Host "  API-Schluessel: $ApiKey" -ForegroundColor Yellow
    if ($apiKeyGenerated) {
        Write-Host "  Jetzt notieren - nach dem ersten Speichern steht er nur noch" -ForegroundColor Yellow
        Write-Host "  verschluesselt in der Datei und laesst sich nicht mehr ablesen." -ForegroundColor Yellow
    } else {
        Write-Host "  Das ist der vorbelegte Schluessel - auf allen so eingerichteten Geraeten" -ForegroundColor Yellow
        Write-Host "  derselbe. Pro Geraet aendern:" -ForegroundColor Yellow
        Write-Host "    curl -X POST -H `"X-Api-Key: $ApiKey`" -H `"Content-Type: application/json`" ``" -ForegroundColor Yellow
        Write-Host "         -d '{\`"newKey\`":\`"...\`"}' http://localhost:$REST_API_PORT/api/v1/config/api-key" -ForegroundColor Yellow
    }
    Write-Host ""
}
if ($Kiosk) {
    Write-Host "  Kiosk:   Browser startet automatisch bei Anmeldung"
    Write-Host "           (Task: '$KIOSK_TASK')"
    if ($DualDisplay) {
        Write-Host "           Zweiter Bildschirm: http://localhost:$Port/display2"
        Write-Host "           Voraussetzung: Windows-Anzeigemodus 'Erweitern'"
    }
}
Write-Host ""
Write-Host "  Verwaltung:"
Write-Host "    Start:     Start-Service $ServiceName"
Write-Host "    Stop:      Stop-Service $ServiceName"
Write-Host "    Status:    Get-Service $ServiceName"
Write-Host "    Logs:      Get-EventLog -LogName Application -Source $ServiceName -Newest 20"
Write-Host "    Entfernen: .\install-service.ps1 -Uninstall"
Write-Host "=========================================="
