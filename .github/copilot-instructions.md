# Projektanweisungen für Copilot

## Arbeitsweise und Quellen

- Beantworte Fragen und dokumentiere Änderungen bevorzugt auf Deutsch. Analysiere vor Änderungen den betroffenen Code, die Tests und die einschlägige Fachdokumentation; übernimm bestehende Konventionen.
- Bei Widersprüchen haben aktueller Code und aktuelle Tests Vorrang vor konsolidierter Fachdokumentation, Roadmap und historischen Einträgen. Dokumentierte, aber nicht verifizierte Aussagen als solche kennzeichnen; keine Test- oder Implementierungsstände erfinden.
- Versionsnummern und Abhängigkeiten aus `app/pubspec.yaml`, Lockdateien, Dockerfiles und der tatsächlich verwendeten Toolchain ermitteln, nicht aus älteren Dokumentationsständen übernehmen.
- Die aktuelle App-Version und Buildnummer ausschließlich in `app/pubspec.yaml` pflegen; aktuelle Dokumentation verweist darauf statt den Wert zu duplizieren. Historische Release-Angaben und ausdrücklich gekennzeichnete Beispiele bleiben erhalten.
- Änderungen möglichst klein und plattformübergreifend halten; keine bestehenden Daten, Konfigurationen oder unbeteiligten Änderungen überschreiben.

## Architektur und Tech-Stack

- `app/`: Flutter-/Dart-App für Mobile, Desktop und Web; Riverpod, PocketBase-Dart-SDK und SQLite gemäß `app/pubspec.yaml`. Bestehende Modelle, Services, Screens und Widgets wiederverwenden und UI, Fachlogik und Persistenz trennen.
- Native Clients verwenden SQLite (`sqflite` auf Mobile, `sqflite_common_ffi` auf Desktop) und synchronisieren mit PocketBase. Web verwendet den direkten PocketBase-Pfad; Änderungen am nativen Sync nicht ohne Prüfung auf Web übertragen.
- Bestehende Zuständigkeiten respektieren: `ArtikelDbService` für lokale Persistenz, `PocketBaseService` für Backend und Authentifizierung, `PocketBaseSyncService` für Datenabgleich und `SyncOrchestrator` für Ablauf, Status und Guards.
- Responsive Layouts und bestehende Breakpoints beibehalten; `ArtikelDetailContent`, `AppTheme` und `AppConfig` nutzen, statt Layout oder Styling unnötig zu duplizieren.
- `server/` enthält das PocketBase-Backend und versionierte JavaScript-Migrationen unter `server/pb_migrations/`. Schemaänderungen über nachvollziehbare Migrationen und passende lokale SQLite-Migrationen durchführen; bestehende Nutzdaten erhalten.
- Docker Compose und die Deployment-Dateien im Repository-Root sowie die Dockerfiles unter `app/` und `server/` sind Teil der Laufzeitumgebung. Die Web-App nutzt Caddy und Laufzeitkonfiguration über `config.js`/`window.ENV_CONFIG`: produktive Generierung und Cache-Regeln beachten; `config.js` nicht cachen. Das statische `app/Caddyfile` ist laut Projektdokumentation nur Referenz. COOP-/COEP-Einstellungen nicht unbegründet entfernen.

## Offline-First und Synchronisation

- Vor jeder Sync-Änderung `docs/SYNC.md` und die zugehörigen Tests lesen. Lokale Änderungen und Löschungen müssen offline erhalten bleiben; bestehende Guards und Konfliktbehandlung nicht umgehen.
- Den dokumentierten Ablauf Push → Pull → Sync-Zeitstempel → nachgelagerter Bild-Download respektieren. Der Orchestrator verhindert überlappende Läufe und doppelte Konfliktoberflächen; offene Konflikte nicht als erledigt behandeln.
- Leeres `etag` kennzeichnet lokale Änderungen; `lastSyncedEtag` ist die Remote-Vergleichsbasis. Bei fehlender Baseline konservativ nach den dokumentierten Konfliktregeln handeln. Lokale Löschung bei zwischenzeitlicher Remote-Änderung ist ein Konflikt, keine stille Löschung.
- Konflikt-Snapshots und die bestehenden Entscheidungen `useLocal`, `useRemote`, `merge` und `skip` samt ihren Schutzregeln erhalten. Create-Timeouts und konkurrierende UUID-Creates gemäß den vorhandenen Recovery-Pfaden behandeln.
- Bilder und Anhänge einschließlich entfernter Bilder gesondert beachten; keine unnötigen Uploads oder stillen Datenverluste verursachen. Die Bildpfad-Sonderregeln aus `docs/SYNC.md` und aktuellem Code prüfen.
- Keine Ausführung im Hintergrund versprechen, wenn das Betriebssystem die App vollständig beendet hat. Relevante Sync-, Konflikt-, Orchestrator- und Persistenztests ergänzen oder anpassen.

## Daten und Sicherheit

- `uuid` ist der geräteübergreifende Schlüssel; `remote_path` bezeichnet die PocketBase-Record-ID. Fachliche und technische Änderungszeitpunkte nicht gleichsetzen. Details zu Tabellen, Feldern und Migrationen stehen in `docs/DATABASE.md`.
- Für Anhänge die aktuelle `attachments`-Implementierung, Größen-/MIME-Grenzen, Berechtigungen und Tests prüfen; historische Datenmodelle nicht ungeprüft wiederbeleben.
- PocketBase-Authentifizierung, Rollen und Zugriffskontrollen beibehalten. App-Lock ist ein zusätzlicher Geräteschutz und kein Ersatz für serverseitige Autorisierung. Entwicklungsmodus und Entwicklungszugänge nicht für Produktion voraussetzen; CORS auf erforderliche Origins beschränken.
- Keine Zugangsdaten, Tokens, personenbezogenen Daten oder Datenbankinhalte unnötig ausgeben, loggen oder einchecken. Lokale bzw. produktive `server/pb_data/`-Daten nicht ohne ausdrückliche Freigabe lesen oder verändern. Für Experimente isolierte Testdaten und konsistente Backups verwenden.
- Über den vorhandenen `AppLogService` loggen; bei Fehlern nach Möglichkeit Fehlerobjekt und Stacktrace übergeben. `docs/LOGGER.md` beachten.

## WSL2, Ausführung und Tests

- In WSL2 Flutter, Dart, Docker und gegebenenfalls MCP-Abhängigkeiten in der WSL-Umgebung prüfen. Das Backend kann vom Repository-Root mit `docker compose up -d` gestartet werden.
- Die geteilte Copilot-MCP-Konfiguration liegt in `.mcp.json`. Auf jedem Rechner müssen `LAGER_APP_ROOT` (absoluter Pfad zum Repository-Root) und `SQLITETESTDBPATH` (absoluter Pfad zu einer isolierten SQLite-Testdatenbank) in der Umgebung des Copilot-Prozesses gesetzt sein. Die Werte unterscheiden sich je Rechner und gehören nicht in die versionierte Konfiguration. Die Testdatenbank muss lokal und getrennt von `server/pb_data/` sein.
- Beispiel für Linux/WSL aus dem Repository-Root:
  ```sh
  export LAGER_APP_ROOT="$(git rev-parse --show-toplevel)"
  export SQLITETESTDBPATH="$HOME/.local/share/lager_app/test.sqlite"
  mkdir -p "$(dirname "$SQLITETESTDBPATH")"
  code .
  ```
- Unter Windows PowerShell `LAGER_APP_ROOT` mit `git rev-parse --show-toplevel` und `SQLITETESTDBPATH` mit einem lokalen Pfad setzen, das Elternverzeichnis anlegen und VS Code aus dieser Sitzung starten. VS Code muss die gesetzten Variablen erben; gegebenenfalls zuvor alle VS-Code-Fenster schließen.
- `.vscode/mcp.json` verwendet das ältere VS-Code-Format und bleibt leer, damit Copilot die Server nicht doppelt bzw. mit einer zweiten Konfiguration lädt. Neue oder gemeinsame MCP-Server nur in `.mcp.json` pflegen.
- Flutter-Befehle im Verzeichnis `app/` ausführen, zunächst gegebenenfalls `flutter pub get`. Für den dokumentierten WSL2-Webserver `flutter run -d web-server --web-port 8888 --web-hostname 0.0.0.0` verwenden; der Port 8888 ist für diesen Entwicklungsmodus vorgesehen. `0.0.0.0` macht den Server auf erreichbaren Netzwerkschnittstellen zugänglich.
- Ports nicht verwechseln: 8888 Flutter-Webserver, 8081 Docker-Web-Frontend, 8080 PocketBase. Ein vorhandenes VS-Code-Startprofil kann abweichende Werte enthalten; tatsächliche Konfiguration prüfen. Auf einem Smartphone verweist `localhost` auf das Smartphone, nicht auf den Entwicklungsrechner.
- Nach Änderungen passende Tests aus `app/` ausführen, insbesondere `flutter analyze` und `flutter test` bzw. gezielte Tests; nicht ausgeführte Prüfungen und Gründe angeben. Bei plattformspezifischen Änderungen die betroffenen Plattformen berücksichtigen.

## Dokumentationsstruktur

- `README.md`: Einstieg, Setup und Überblick; `docs/prompt.txt`: zentraler Projektkontext und Quellenpriorität.
- `docs/ARCHITECTURE.md`: Architektur; `docs/DATABASE.md`: Datenmodell und Migrationen; `docs/SYNC.md`: verbindliche Sync-Details und Edge Cases; `docs/LOGGER.md`: Logging.
- `docs/TESTING.md`: Testorganisation und Teststand; `docs/OPTIMIZATIONS.md`: Roadmap und offene Punkte; `docs/DEV_SETUP.md`, `INSTALL.md` und `DEPLOYMENT.md`: Entwicklungs- und Betriebsanleitungen.
- Bei funktionalen Änderungen betroffene Fachdokumente und Tests aktualisieren; Roadmap, `CHANGELOG.md` und `docs/HISTORY.md` bei Bedarf ergänzen. Historische Einträge nicht als aktuellen Implementierungsstand ausgeben.