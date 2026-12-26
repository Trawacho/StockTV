# ============================================
#  StockTV - Windows Service installieren
#
#  Das Skript fragt die Optionen beim Start ab:
#    - aktuelle Version von GitHub herunterladen? (Vorgabe: ja, wenn kein Paket neben dem Skript liegt)
#    - Windows-Dienst installieren / aktualisieren?
#    - Kiosk-Modus einrichten? (Browser startet bei Anmeldung automatisch)
#  Es erhoeht die Rechte automatisch, falls es nicht als Administrator gestartet wurde.
#
#  Falls die ExecutionPolicy das Starten verhindert:
#    powershell.exe -ExecutionPolicy Bypass -File .\install-service.ps1
#
#  Kiosk mit zweiter, gespiegelter Anzeige (zwei Bildschirme, Modus "Erweitern"):
#    .\install-service.ps1 -NoPrompt -Download -Kiosk -DualDisplay
#
#  Eigener bzw. zufaelliger Schluessel fuer die REST-Schnittstelle (Port 8098):
#    .\install-service.ps1 -ApiKey "eigener-schluessel"
#    .\install-service.ps1 -GenerateApiKey
#
#  Ohne Rueckfragen (Skripte, Fernwartung) - Parameter beantworten die Fragen vorab:
#    .\install-service.ps1 -NoPrompt -Download -Kiosk     # Download + Dienst + Kiosk
#    .\install-service.ps1 -NoPrompt                      # nur Dienst, Paket neben dem Skript
#    .\install-service.ps1 -NoPrompt -NoService -Kiosk    # nur Kiosk, kein Dienst
#  Ohne -NoPrompt werden nur die Fragen gestellt, die per Parameter nicht beantwortet sind.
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
    [switch]$NoService,                 # Windows-Dienst nicht installieren/aktualisieren

    # Schluessel der REST-Schnittstelle. Vorbelegt, damit alle Geraete gleich eingerichtet
    # sind und niemand pro Geraet einen Wert nachhalten muss (wie bei StockTvKiosk).
    # Der Preis dafuer: wer ihn von einem Geraet kennt, kommt auf alle. Er ist eine Huerde
    # gegen versehentliche Zugriffe, kein Geraeteschutz. Pro Geraet aendern geht mit
    # -GenerateApiKey, mit -ApiKey oder spaeter ueber POST /api/v1/config/api-key.
    # Wird nur in eine NEUE Geraete-Konfiguration geschrieben - eine vorhandene behaelt ihren.
    [string]$ApiKey      = "Secret4StockTV?",
    [switch]$GenerateApiKey,            # Statt des vorbelegten einen zufaelligen Schluessel erzeugen

    [switch]$NoPrompt,                  # Keine Rueckfragen; nicht gesetzte Optionen = Standard
    [switch]$Uninstall,
    [switch]$Relaunched                 # intern: vom Skript selbst mit erhoehten Rechten gestartet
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
#  Hilfsfunktionen
# ============================================

function Test-Interactive {
    try { return ([Environment]::UserInteractive -and -not [Console]::IsInputRedirected) }
    catch { return $false }
}

# Im erhoehten Fenster (-Relaunched) schliesst sich die Konsole sonst sofort - Meldungen gingen verloren.
function Wait-BeforeClose {
    if ($Relaunched -and (Test-Interactive)) {
        try { Read-Host "Enter zum Beenden" | Out-Null } catch { }
    }
}

function Exit-WithError([string]$Message) {
    Write-Host ""
    Write-Host "FEHLER: $Message" -ForegroundColor Red
    Wait-BeforeClose
    exit 1
}

function Read-YesNo([string]$Question, [bool]$Default) {
    $hint = if ($Default) { "[J/n]" } else { "[j/N]" }
    while ($true) {
        $a = (Read-Host "$Question $hint").Trim()
        if ($a -eq "")          { return $Default }
        if ($a -match "^[JjYy]") { return $true }
        if ($a -match "^[Nn]")   { return $false }
    }
}

# Welche noetigen Dateien fehlen im Paketverzeichnis?
function Get-MissingPackageFiles([string]$Dir, [bool]$WithKiosk, [bool]$WithDual = $false) {
    $need = @("StockTvBlazor.exe")
    if ($WithKiosk) { $need += "start-kiosk.ps1" }
    if ($WithKiosk -and $WithDual) { $need += "start-kiosk-dual.ps1" }
    return @($need | Where-Object { -not (Test-Path (Join-Path $Dir $_)) })
}

function Write-PackageHelp {
    Write-Host "  Das Skript muss in einem entpackten StockTV-Paket (stocktv-windows-x64.zip) liegen"
    Write-Host "  oder die Frage nach dem Download mit 'J' beantworten bzw. -Download angeben (laedt das aktuelle Release von GitHub)."
}

# Unerwartete Fehler: Meldung zeigen und Fenster offen halten
trap {
    Write-Host ""
    Write-Host "FEHLER: $($_.Exception.Message)" -ForegroundColor Red
    Wait-BeforeClose
    exit 1
}

# ============================================
#  Optionen abfragen und Paket pruefen
#  (vor der Rechteerhoehung, damit Fragen und Fehler im urspruenglichen Fenster erscheinen)
# ============================================

# StockTV wird nur als 64-Bit-Anwendung (win-x64) ausgeliefert. Auf 32-Bit-Windows liesse sich der Dienst
# zwar anlegen, scheitert aber beim Start (Ereignis 7000: "mit der ausgefuehrten Windows-Version nicht kompatibel").
if (-not $Uninstall -and -not [Environment]::Is64BitOperatingSystem) {
    Exit-WithError "StockTV benoetigt ein 64-Bit-Windows (x64). Dieser Rechner laeuft mit einem 32-Bit-Betriebssystem."
}

if (-not $Uninstall) {
    if (-not $SourceDir) { $SourceDir = $PSScriptRoot }

    $interactive = (-not $NoPrompt) -and (Test-Interactive)
    if ($interactive) {
        $packageHere = (Get-MissingPackageFiles $SourceDir $false).Count -eq 0

        Write-Host "=========================================="
        Write-Host "   StockTV Setup - bitte Optionen waehlen"
        Write-Host "==========================================`n"

        if (-not $PSBoundParameters.ContainsKey('Download')) {
            if (-not $packageHere) { Write-Host "  (Neben dem Skript liegt kein StockTV-Paket.)" }
            $Download = Read-YesNo "Aktuelle Version von GitHub herunterladen?" (-not $packageHere)
        }
        if (-not $PSBoundParameters.ContainsKey('NoService')) {
            $NoService = -not (Read-YesNo "Windows-Dienst installieren / aktualisieren?" $true)
        }
        if (-not $PSBoundParameters.ContainsKey('Kiosk')) {
            if (Test-Path $KIOSK_SENTINEL) {
                Write-Host "  Kiosk-Modus war bereits eingerichtet - wird erneuert."
                $Kiosk = $true
            } else {
                $Kiosk = Read-YesNo "Kiosk-Modus einrichten (Browser startet bei Anmeldung)?" $true
            }
        }
        # Zwei Bildschirme: nur beim Ersteinrichten fragen; nachtraeglich umstellen per -DualDisplay
        if ($Kiosk -and -not $PSBoundParameters.ContainsKey('DualDisplay') -and -not (Test-Path $KIOSK_SENTINEL)) {
            $DualDisplay = Read-YesNo "Zweiten Bildschirm fuer die gegenueberliegende Bahnseite nutzen?" $false
        }
        Write-Host ""
    } elseif (Test-Path $KIOSK_SENTINEL) {
        $Kiosk = $true   # Kiosk war beim Erstinstall aktiviert -> immer neu einrichten
    }

    # Dual-Sentinel gewinnt: einmal auf zwei Bildschirme eingerichtet, bleibt es dabei
    # (sonst wuerde ein normales Update die zweite Anzeige stillschweigend entfernen).
    # Zurueck auf einen Bildschirm geht ausdruecklich mit -DualDisplay:$false.
    if ((Test-Path $KIOSK_SENTINEL_DUAL) -and -not $PSBoundParameters.ContainsKey('DualDisplay')) {
        $Kiosk = $true
        $DualDisplay = $true
        if ($interactive) { Write-Host "  (Zwei Bildschirme waren bereits eingerichtet - bleibt so.)" }
    }

    # Ohne Download muss das Paket hier liegen - sonst wuerde Copy-Item ein beliebiges Verzeichnis (z.B. C:\) kopieren
    if (-not $Download) {
        $missing = Get-MissingPackageFiles $SourceDir ([bool]$Kiosk) ([bool]$DualDisplay)
        if ($missing.Count -gt 0) {
            Write-Host ""
            Write-Host "In '$SourceDir' fehlt: $($missing -join ', ')" -ForegroundColor Yellow
            Write-PackageHelp
            Exit-WithError "Kein vollstaendiges StockTV-Paket gefunden."
        }
    }
}

# Adminrechte pruefen - bei Bedarf selbst neu starten (elevated)
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Keine Administratorrechte - starte mit erhoehten Rechten neu..."
    $argList = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -NoPrompt -Relaunched"
    $handled = @("Download", "Kiosk", "DualDisplay", "NoService", "NoPrompt", "Relaunched")
    foreach ($key in $PSBoundParameters.Keys) {
        if ($handled -contains $key) { continue }
        $val = $PSBoundParameters[$key]
        if ($val -is [switch]) {
            if ($val.IsPresent) { $argList += " -$key" }
        } else {
            $argList += " -$key `"$val`""
        }
    }
    # Die im Dialog gegebenen Antworten uebernehmen (nicht gesetzt = Nein)
    if ($Download)  { $argList += " -Download" }
    if ($Kiosk)     { $argList += " -Kiosk" }
    if ($DualDisplay) { $argList += " -DualDisplay" }
    if ($NoService) { $argList += " -NoService" }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    exit
}

# ============================================
#  GitHub-Download (optional)
# ============================================

if ($Download -and -not $Uninstall) {
    Write-Host "Suche neueste Version auf GitHub..."

    $headers  = @{ "User-Agent" = "install-service.ps1" }
    $release  = Invoke-RestMethod -Uri "https://api.github.com/repos/$REPO/releases/latest" -Headers $headers
    $asset    = $release.assets | Where-Object { $_.name -eq $ASSET_NAME }

    if (-not $asset) {
        Exit-WithError "Kein Asset '$ASSET_NAME' im Release $($release.tag_name) gefunden."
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

    $missing = Get-MissingPackageFiles $SourceDir ([bool]$Kiosk) ([bool]$DualDisplay)
    if ($missing.Count -gt 0) {
        Exit-WithError "Das heruntergeladene Paket ($($release.tag_name)) ist unvollstaendig - es fehlt: $($missing -join ', ')"
    }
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

    Wait-BeforeClose
    exit 0
}

# ============================================
#  Installieren / Aktualisieren
# ============================================

$exe = Join-Path $InstallDir "StockTvBlazor.exe"

Write-Host "=========================================="
Write-Host "   StockTV Windows Service Setup"
Write-Host "   Quelle:  $SourceDir"
Write-Host "   Ziel:    $InstallDir"
Write-Host "   Port:    $Port"
Write-Host ("   Dienst:  " + $(if ($NoService) { "nein" } else { "ja" }))
Write-Host ("   Kiosk:   " + $(if ($Kiosk) { if ($DualDisplay) { "ja (zwei Bildschirme)" } else { "ja" } } else { "nein" }))
Write-Host "==========================================`n"

# Quelle und Ziel identisch (Skript laeuft aus dem Installationsverzeichnis): es gibt nichts zu kopieren
$needCopy = (Resolve-Path $SourceDir).Path.TrimEnd('\') -ine $(if (Test-Path $InstallDir) { (Resolve-Path $InstallDir).Path.TrimEnd('\') } else { "" })

# Dienst stoppen und auf vollstaendiges Beenden warten (mind. 30 Sek.) - nur noetig, wenn Dateien ersetzt werden
$existingSvc = Get-Service $ServiceName -ErrorAction SilentlyContinue
if ($needCopy -and $existingSvc -and $existingSvc.Status -eq "Running") {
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
if ($needCopy) {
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

if ($NoService) {
    Write-Host "Dienst-Installation uebersprungen (Option: kein Dienst)."
} else {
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
}

# Dienst starten
$status = "nicht installiert"
if (Get-Service $ServiceName -ErrorAction SilentlyContinue) {
    Write-Host "Starte Dienst..."
    Start-Service $ServiceName
    Start-Sleep -Seconds 2
    $status = (Get-Service $ServiceName).Status
}

# ============================================
#  Kiosk-Modus einrichten / pruefen
# ============================================

if ($Kiosk) {
    Write-Host "`nKiosk-Modus wird eingerichtet..."

    # Bei zwei Bildschirmen die Dual-Variante ueber start-kiosk.ps1 legen. Alles
    # Weitere (Portersetzung, Scheduled Task) arbeitet dann unveraendert damit.
    if ($DualDisplay) {
        if (-not (Test-Path $KIOSK_SCRIPT_DUAL)) {
            Exit-WithError "start-kiosk-dual.ps1 nicht gefunden in $InstallDir"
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

    # Scheduled Task anlegen / aktualisieren (laeuft fuer alle Benutzer der Gruppe "Users")
    $action = New-ScheduledTaskAction `
        -Execute "powershell.exe" `
        -Argument "-NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$KIOSK_SCRIPT`""

    $trigger = New-ScheduledTaskTrigger -AtLogOn

    $settings = New-ScheduledTaskSettingsSet `
        -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -MultipleInstances IgnoreNew

    # Gruppe ueber die SID angeben: der Name ist sprachabhaengig ("BUILTIN\Benutzer" auf deutschem Windows),
    # "BUILTIN\Users" scheitert dort mit 0x80070534 (Zuordnung von Kontennamen und SIDs).
    $principal = New-ScheduledTaskPrincipal `
        -GroupId "S-1-5-32-545" `
        -RunLevel Limited

    Register-ScheduledTask `
        -TaskName $KIOSK_TASK `
        -Action $action `
        -Trigger $trigger `
        -Principal $principal `
        -Settings $settings `
        -Force `
        -ErrorAction Stop | Out-Null

    # Register-ScheduledTask meldet manche Fehler nur als nicht abbrechenden Fehler - deshalb nachpruefen
    if (-not (Get-ScheduledTask -TaskName $KIOSK_TASK -ErrorAction SilentlyContinue)) {
        Exit-WithError "Der geplante Task '$KIOSK_TASK' konnte nicht angelegt werden (siehe Meldung oben)."
    }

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
Write-Host "  Verwaltung (in einer PowerShell als Administrator):"
Write-Host "    Start:     Start-Service $ServiceName"
Write-Host "    Stop:      Stop-Service $ServiceName"
Write-Host "    Status:    Get-Service $ServiceName"
Write-Host "    Logs:      Get-EventLog -LogName Application -Source $ServiceName -Newest 20"
Write-Host "    Entfernen: .\install-service.ps1 -Uninstall"
Write-Host "=========================================="

Wait-BeforeClose
