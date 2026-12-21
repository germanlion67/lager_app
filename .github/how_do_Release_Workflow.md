# GitHub Actions Workflows

Diese Dokumentation beschreibt die automatisierten Abläufe im Repository `lager_app`. Die CI/CD-Struktur konzentriert sich auf die Erstellung von Docker-Images, Plattform-spezifischen Binaries und die kontinuierliche Wartung.

## Workflow-Übersicht

| Workflow | Trigger (Wann?) | Hauptaufgabe |
| :--- | :--- | :--- |
| **`docker-build-push_manuell.yml`** | Manuell (`workflow_dispatch`) | Baut Docker-Images (Web & PocketBase) für den ausgewählten Git-Ref und pusht sie in die GHCR. |
| **`release.yml`** | Manuell (`workflow_dispatch`) | Erstellt Git-Tags, baut APKs, Windows- & Linux-Binaries sowie Docker-Images und erstellt ein GitHub Release. |
| **`flutter-maintenance.yml`** | Wöchentlich (Mo, 04:00) oder manuell | Führt `analyze` und `test` aus, prüft auf veraltete Pakete (`pub outdated`). |

---

## Release Workflow

Dieser Workflow automatisiert den Prozess zur Erstellung einer neuen Version der App für Endnutzer, einschließlich Testing und Artefakt-Erstellung.

### Verwendung

1. Gehe zu **Actions** in GitHub.
2. Wähle den Workflow **"Release - Build and Deploy"**.
3. Klicke auf **"Run workflow"**.
4. Wähle den gewünschten Branch und gib dessen Versionsnummer ein (z. B. `1.3.4`). Ein beliebiger Commit-SHA ist kein Dispatch-Ref; für einen bestimmten Commit zunächst einen Branch darauf setzen.
5. Klicke auf **"Run workflow"**.

Vor dem Start muss die `version` in `app/pubspec.yaml` dieses Refs beispielsweise
`1.3.4+104` sein. Eingabe und Tag enthalten nur `1.3.4` beziehungsweise
`v1.3.4`; die positive Buildnummer kommt aus der Datei. Unterstützt werden nur
numerische Versionen `MAJOR.MINOR.PATCH+BUILD` ohne führende Nullen und ohne
Prerelease. Alle vier Komponenten dürfen wegen Windows höchstens 65535 sein.
Leere, doppelte, mehrdeutige oder abweichende Versionsangaben brechen **vor**
dem Erstellen und Pushen des Tags ab. Bei Auswahl eines Tag-Refs muss auch dessen
Name exakt `v` plus der eingegebenen Version sein. Ein Start auf einem bestehenden Tag
verwendet denselben manuellen Ablauf und versucht weiterhin, einen neuen Tag zu
erstellen; vorhandene Tags werden nicht wiederverwendet. Der Workflow hat keinen
automatischen Tag-Push-Trigger.

Optional kann eine PocketBase-URL angegeben werden. Leer- und Steuerzeichen sind nicht
erlaubt. Die URL wird in die Builds übernommen und ist kein Geheimnis; keine
Zugangsdaten oder Tokens eintragen. Bei leerer Eingabe bleibt das jeweilige
Standardverhalten des Builds erhalten.

**Der Workflow führt folgende Schritte aus:**
1. **Create Version Tag**: Testet die Versionsprüfung, vergleicht Eingabe und Pubspec und pusht erst danach den Git-Tag `v1.3.4`.
2. **Run Tests**: Analysiert den Code (`analyze`) und führt Unit-Tests aus.
3. **Build Android**: Erstellt APK und App Bundle parallel zu den Desktop-Builds.
4. **Build Windows**: Erstellt die Windows Executable und verpackt sie als ZIP.
5. **Build Linux**: Erstellt das Linux-Binary-Paket (TAR.GZ).
6. **Docker**: Baut und pusht die Web- und PocketBase-Images parallel zu den nativen Builds.
7. **Create GitHub Release**: Sammelt alle Artefakte und erstellt ein offizielles Release mit Download-Links.

### Versionsprüfung der Build-Artefakte

- **Android:** `aapt` liest `versionName` und `versionCode` aus der gebauten APK;
  Bundletool liest beide Werte aus dem Manifest des gebauten App Bundles. Die
  gepinnte Bundletool-Datei wird heruntergeladen und per SHA-256 geprüft.
- **Windows:** Die numerischen Datei- und Produktversionen der gebauten EXE
  müssen jeweils `MAJOR.MINOR.PATCH.BUILD` entsprechen.
- **Linux:** Die vom Flutter-Build erzeugte `version.json` im Bundle wird auf
  Version und Buildnummer geprüft. Das ist keine Prüfung einer eigenständigen
  Versionsressource im ELF-Binary.
- **Docker/Web und PocketBase:** Die Image-Tags werden aus dem geprüften Git-Tag
  abgeleitet; eine Prüfung der Version und Buildnummer im fertigen Image erfolgt
  derzeit nicht. PocketBase hat zudem eine eigene Backend-Version.

Fehlende, nicht lesbare oder abweichende Metadaten lassen den jeweiligen
Build-Job vor dem Hochladen scheitern und verhindern das GitHub Release. Der
Git-Tag wurde dann bereits erstellt; parallel können Docker-Images bereits
veröffentlicht worden sein. Vor einem erneuten Lauf Tag und gegebenenfalls
Images gezielt prüfen und das weitere Vorgehen abstimmen. Die Prüfskripte können
lokal mit `python3 -m unittest discover -s .github/scripts -p 'test_*.py' -v`
ausgeführt werden; sie benötigen Python und PyYAML (im Workflow `6.0.2`) und
ersetzen keinen vollständigen Release-Build. Die Pubspec wird als YAML gelesen;
der Versionswert muss zusätzlich in der einfachen Form `version: ...` stehen.
Komplexe oder zusammengeführte Schlüssel auf oberster Ebene werden abgelehnt.

### Build-Artefakte

Nach erfolgreichem Durchlauf stehen im Release folgende Dateien bereit:
- **Android APK**: `app-release.apk` – Für die direkte Installation auf Geräten.
- **Android App Bundle**: `app-release.aab` – Für den Google Play Store.
- **Windows**: `windows-release-[version].zip` – Enthält die ausführbare `.exe`.
- **Linux**: `linux-release-[version].tar.gz` – Bundle für Linux-Desktop.

---

## Docker & Container Registry

Der Workflow **`docker-build-push_manuell.yml`** stellt bei manuellem Start aktuelle Docker-Images für Web-Version und Backend (PocketBase) bereit.

- **Registry:** `ghcr.io/germanlion67/lager_app_web` und `ghcr.io/germanlion67/lager_app_pocketbase`
- **Tags:** 
  - Branch-Refs wie `main`
  - `latest` auf dem Default-Branch
  - Semver-Tags wie `1.0.0`, `1.0`, `1`, wenn der Workflow auf einem passenden Git-Tag-Ref ausgeführt wird
- **Qualitätssicherung:** Code-Analyse, Tests und der WASM-Web-Build laufen im separaten Workflow **`ci.yml`**.

---

## Wartung (Maintenance)

Um die langfristige Stabilität zu gewährleisten, läuft montags automatisch der **Flutter Maintenance** Workflow:
- **System-Check:** Führt `flutter doctor` aus.
- **Abhängigkeits-Reports:** Erstellt Berichte über veraltete Flutter-Pakete (`build/reports/outdated-*.txt`).
- **Statische Analyse:** Stellt sicher, dass neuer Code den Linting-Regeln entspricht.
- **Automatisierte Tests:** Führt die Test-Suite aus, um Regressionen zu vermeiden.

### Fehlerbehebung

Falls ein Workflow fehlschlägt:
- **Logs prüfen:** Untersuche die Fehlermeldungen direkt im GitHub Actions-Tab.
- **Tag existiert bereits:** Git-Tags können nicht überschrieben werden. Lösche den Tag ggf. manuell oder wähle eine neue Version.
- **Tests lokal ausführen:** Stelle sicher, dass `flutter test` und `flutter analyze` lokal keine Fehler werfen.
- **Berechtigungen:** Für Docker-Builds muss das GitHub-Token Schreibrechte für "Packages" besitzen.
