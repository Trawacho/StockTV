# build/windows — Windows Build & Deploy

Skripte zum Bauen und Installieren von StockTV als **Windows Service** auf einem Windows-Rechner (x64).

---

## Dateien

### [publish-windows.ps1](publish-windows.ps1)

**PowerShell-Skript (Windows)** — Baut das Projekt für `win-x64` und erstellt ein Release-Zip oder deployt direkt per WinRM (PowerShell Remoting).

**Nur bauen:**
```powershell
.\publish-windows.ps1
```
Ausgabe: `build/windows/publish/` + `build/windows/stocktv-windows-x64.zip`

**Bauen + direkt deployen (WinRM muss auf Zielrechner aktiv sein):**
```powershell
.\publish-windows.ps1 -TargetHost 192.168.1.xx
```

**Erstinstallation (inkl. Service-Anlage):**
```powershell
.\publish-windows.ps1 -TargetHost 192.168.1.xx -Install
```

| Parameter      | Standard        | Beschreibung |
|----------------|-----------------|---|
| `-TargetHost`  | *(leer)*        | Ziel-IP/-Hostname. Ohne diesen Parameter wird nur gebaut. |
| `-TargetUser`  | *(leer)*        | Windows-Benutzername auf dem Zielrechner (optional) |
| `-InstallDir`  | `C:\StockTV`    | Installationsverzeichnis |
| `-ServiceName` | `StockTV`       | Name des Windows-Dienstes |
| `-Install`     | *(Switch)*      | Erstinstallation: Windows-Dienst anlegen |

---

### [install-service.ps1](install-service.ps1)

**Lokales PowerShell-Skript** — Läuft direkt auf dem Zielrechner (als Administrator). Installiert oder aktualisiert StockTV als Windows Service.

**Interaktiv (Normalfall):** Das Skript fragt beim Start, was es tun soll:

1. Aktuelle Version von GitHub herunterladen? *(Vorgabe ja, wenn neben dem Skript kein Paket liegt)*
2. Windows-Dienst installieren / aktualisieren? *(Vorgabe ja)*
3. Kiosk-Modus einrichten? *(Vorgabe ja; war er schon eingerichtet, wird er ohne Rückfrage erneuert)*

```powershell
.\install-service.ps1
```

Wird nicht heruntergeladen und liegt kein vollständiges Paket (`StockTvBlazor.exe`, mit Kiosk auch
`start-kiosk.ps1`) neben dem Skript, bricht es vor jeder Änderung mit einer Meldung ab.

**Ohne Rückfragen (Skripte, Fernwartung):**
```powershell
.\install-service.ps1 -NoPrompt -Download -Kiosk              # Download + Dienst + Kiosk
.\install-service.ps1 -NoPrompt -NoService -Kiosk             # nur Kiosk, kein Dienst
.\install-service.ps1 -NoPrompt -Download -InstallDir "D:\StockTV" -Port 8080
```

**Eigener bzw. zufälliger API-Schlüssel für die REST-Schnittstelle:**
```powershell
.\install-service.ps1 -Download -ApiKey "eigener-schluessel"
.\install-service.ps1 -Download -GenerateApiKey
```

**Dienst deinstallieren:**
```powershell
.\install-service.ps1 -Uninstall
```

| Parameter      | Standard     | Beschreibung |
|----------------|--------------|---|
| `-Download`    | *(Switch)*   | Beantwortet die Download-Frage mit *ja*: neueste Version von GitHub Releases laden |
| `-Kiosk`          | *(Switch)*      | Beantwortet die Kiosk-Frage mit *ja*: Browser startet bei Anmeldung automatisch |
| `-NoService`   | *(Switch)*   | Beantwortet die Dienst-Frage mit *nein*: Dienst und Firewall-Regeln nicht anlegen |
| `-NoPrompt`    | *(Switch)*   | Keine Rückfragen; nicht gesetzte Optionen = Vorgabe (kein Download, Dienst ja, kein Kiosk) |
| `-KioskUser`      | `stocktv-kiosk` | Name des lokalen Kiosk-Benutzers |
| `-KioskPassword`  | `stocktv`       | Passwort des Kiosk-Benutzers |
| `-SourceDir`   | Skript-Verzeichnis | Quellverzeichnis mit den App-Dateien (ohne `-Download`) |
| `-InstallDir`  | `C:\StockTV` | Zielverzeichnis |
| `-ServiceName` | `StockTV`    | Name des Windows-Dienstes |
| `-Port`        | `8080`       | HTTP-Port |
| `-ApiKey`      | `Secret4StockTV?` | Schlüssel der REST-Schnittstelle (Port 8098) — nur bei neuer Gerätedatei |
| `-GenerateApiKey` | *(Switch)* | Zufälligen Schlüssel statt des vorbelegten erzeugen |
| `-Uninstall`   | *(Switch)*   | Dienst + Kiosk-Task stoppen und löschen |

**Hinweis:** Das Skript erhöht die Rechte automatisch (UAC-Prompt), falls es nicht als Administrator gestartet wurde.

**Voraussetzung:** 64-Bit-Windows (x64). Auf 32-Bit-Windows bricht das Skript mit einer Meldung ab (der Dienst würde
sonst mit Ereignis 7000 „nicht kompatibel“ scheitern); ein 32-Bit-Build wird nicht angeboten.

**Sicherheitswarnung beim Start?** Eine aus dem Internet geladene Skriptdatei fragt vor der Ausführung nach. Vorher einmal
`Unblock-File .\install-service.ps1` ausführen oder mit `powershell.exe -ExecutionPolicy Bypass -File .\install-service.ps1` starten.

Falls die **ExecutionPolicy** das Starten verhindert, einmalig so aufrufen:
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\install-service.ps1
```

---

## Installationsablauf

### Variante A — Automatisch von GitHub (empfohlen)

Nur `install-service.ps1` auf den Zielrechner kopieren und ausführen. Die Frage nach dem Download mit `J`
beantworten (ist die Vorgabe, wenn kein Paket neben dem Skript liegt), dann Dienst- und Kiosk-Frage:

```powershell
.\install-service.ps1
```

Das Skript lädt dann das neueste `stocktv-windows-x64.zip` von GitHub Releases,
entpackt es in ein temporäres Verzeichnis und installiert den Windows-Dienst.

### Variante B — Manuelles ZIP (ohne Internetzugang)

1. `stocktv-windows-x64.zip` von [GitHub Releases](https://github.com/Trawacho/StockTV/releases) herunterladen
2. ZIP auf den Zielrechner kopieren und entpacken (z.B. nach `C:\StockTV-Install\`)
3. PowerShell öffnen und im entpackten Ordner ausführen (Download-Frage mit `N` beantworten,
   die Rechte werden bei Bedarf automatisch erhöht):
   ```powershell
   cd C:\StockTV-Install
   .\install-service.ps1
   ```
4. Web-UI im Browser öffnen: `http://localhost:8080`

### Variante C — Direkt vom Entwicklungsrechner (WinRM)

```powershell
.\publish-windows.ps1 -TargetHost 192.168.1.xx -Install
```

---

## Kiosk-Modus

Mit Kiosk-Modus (Frage beim Start bzw. `-Kiosk`) öffnet Edge oder Chrome bei jeder Benutzeranmeldung automatisch im Vollbild ohne
jede Browserleiste (`--kiosk`). Ideal für TV-Displays, auf denen kein manueller Start notwendig sein soll.

**Was der Kiosk-Modus einrichtet:**

- Lokaler Windows-Benutzer `stocktv-kiosk` (Passwort wird beim Setup abgefragt)
- Autologin in der Registry — der Kiosk-Benutzer meldet sich nach jedem Reboot automatisch an
- `C:\StockTV\start-kiosk.ps1` — wartet bis der StockTV-Dienst erreichbar ist, startet dann den Browser
- `C:\StockTV\kiosk-profile\` — Browser-Profil mit deaktivierten Übersetzungs- und Benachrichtigungs-Dialogen
- `C:\StockTV\start-kiosk-dual.ps1` — Variante für zwei Bildschirme; wird bei `-DualDisplay`
  über `start-kiosk.ps1` gelegt, sodass Portersetzung und Scheduled Task unverändert greifen.
  Sie öffnet auf dem zweiten Bildschirm zusätzlich `http://localhost:8080/display2` mit eigenem
  Profil `kiosk-profile-mirror` — die spiegelverkehrte Anzeige für die gegenüberliegende
  Bahnseite (nur Anzeige, keine Eingabe). Voraussetzung: Anzeigemodus „Erweitern" statt
  „Duplizieren".
- Windows Scheduled Task `StockTV Kiosk` — führt das Skript bei Anmeldung jedes Benutzers aus (Gruppe `Users`)
- Sentinel-Datei `C:\StockTV\.kiosk` — merkt sich, dass Kiosk aktiv ist; bei Updates wird er automatisch neu eingerichtet
- Sentinel-Datei `C:\StockTV\.kiosk-dual` — merkt sich die Zwei-Bildschirm-Variante; Updates behalten
  sie bei, Zurückstellen ausdrücklich mit `-DualDisplay:$false`

**Unterstützte Browser** (in dieser Reihenfolge gesucht): Microsoft Edge, Google Chrome.

**Kiosk nachträglich aktivieren:**

Skript erneut starten und die Kiosk-Frage mit `J` beantworten, oder nur den Kiosk neu einrichten:

```powershell
.\install-service.ps1 -NoPrompt -NoService -Kiosk
```

**Zwei Bildschirme:**

```powershell
.\install-service.ps1 -Download -Kiosk -DualDisplay
```

**Kiosk deaktivieren** (ohne Dienst zu entfernen): Task manuell löschen und `.kiosk` entfernen, oder:

```powershell
.\install-service.ps1 -Uninstall
.\install-service.ps1              # neu installieren, Kiosk-Frage mit N beantworten
```

---

## Dienstverwaltung

Die Befehle brauchen eine PowerShell **als Administrator**; sonst meldet `Start-Service` „Der Dienst … kann nicht auf dem Computer . geöffnet werden“.

```powershell
# Status anzeigen
Get-Service StockTV

# Starten / Stoppen / Neu starten
Start-Service StockTV
Stop-Service StockTV
Restart-Service StockTV

# Logs (Windows Event Log)
Get-EventLog -LogName Application -Source StockTV -Newest 20

# Oder: Datei-Logs unter
# C:\StockTV\_logs\
```

---

## Hinweise

- StockTV läuft auf Port **8080** (HTTP). HTTPS ist nicht konfiguriert.
- Die REST-Schnittstelle auf Port **8098** startet nur, wenn in `stocktv.device.json` ein
  API-Schlüssel eingetragen ist (oder `BindAddress` auf `127.0.0.1` steht). Das Skript legt die
  Datei bei der Erstinstallation mit Schlüssel an (vorbelegt `Secret4StockTV?`, auf allen so
  eingerichteten Geräten gleich) und gibt den Port 8098 in der Firewall frei. Eine vorhandene
  Datei bleibt bei Updates unverändert. Details in
  [INSTALL.md](../../INSTALL.md#fernsteuerung-über-die-rest-schnittstelle).
- Konfiguration liegt in `C:\StockTV\_config\` — drei Dateien: `stocktv.device.json` (Gerät,
  enthält den API-Schlüssel), `stocktv.config.json` (Betrieb) und `stocktv.state.json`
  (laufender Spielstand). Eine alte Einzeldatei wird beim ersten Start automatisch aufgeteilt.
  Details in [INSTALL.md](../../INSTALL.md#konfigurationsdateien).
- Der Dienst startet automatisch mit Windows.
- `UseWindowsService()` ist in `Program.cs` aktiv — auf Nicht-Windows-Systemen oder bei direktem Start als Konsolen-App hat das keinen Einfluss.
