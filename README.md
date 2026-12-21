# 📦 Lager_app

[![CI](https://img.shields.io/github/actions/workflow/status/germanlion67/lager_app/ci.yml?branch=main&label=CI&logo=github)](https://github.com/germanlion67/lager_app/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/germanlion67/lager_app?label=Version&logo=github)](https://github.com/germanlion67/lager_app/releases/latest)
[![Licenses](https://img.shields.io/badge/Licenses-documented-blueviolet.svg)](licenses/README.md)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.9-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![PocketBase](https://img.shields.io/badge/PocketBase-0.36.6-B8DBE4?logo=pocketbase)](https://pocketbase.io)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20Web%20%7C%20Linux%20%7C%20Windows-blue)]()


Eine professionelle, plattformübergreifende Lagerverwaltung für Elektronikbauteile und Kleinteile.  
Gebaut mit **Flutter** für maximale Portabilität und **PocketBase** als schlankes, performantes Backend.

**Technologien:** Flutter · PocketBase · Docker

Die aktuelle App-Version und Buildnummer stehen ausschließlich in
[`app/pubspec.yaml`](app/pubspec.yaml). Versionsangaben im Changelog und in der
Historie dokumentieren frühere Stände.

---

## 🚀 Auf einen Blick

Die **Lager_app** ist eine **Offline-First**-Lösung.  
Sie bietet die Geschwindigkeit einer lokalen App mit der Sicherheit einer zentralen Datenbank.

- 📱 **Mobile (Android):** Lokale SQLite-Datenbank, periodischer Sync während die App läuft
- 🖥️ **Desktop (Linux/Windows):** Native Performance mit lokaler Datenhaltung
- 🌐 **Web (Docker):** Direkter Zugriff auf die Cloud-Daten ohne Installation

> ℹ️ **Ab v0.8.2:** App-Lock mit biometrischer Authentifizierung für mobile Plattformen.
> ℹ️ **Ab v0.8.9:** Smart-Sync für hocheffizienten Daten & Bild-Abgleich

---

## ✨ Kern-Features

- 📦 **Artikelverwaltung:** Erfassung mit Name, Beschreibung, Ort, Fach und automatischer Artikelnummer
- 📷 **Scanner & Bilder:** QR-/Barcode-Scanner (Mobile) und Bildanhänge (Kamera/Galerie)
- 📎 **Dokumentenverwaltung:** Dokumente (PDF, DOCX, XLSX u. a.) direkt zum Artikel hochladen, synchronisieren und öffnen
- 🔄 **Smart-Sync:** Offline-First-Synchronisation mit Konflikterkennung, bewusster Konfliktauflösung, Bild-Abgleich und robustem Recovery bei Netzwerk-/Create-Rennen.
- 🔐 **App-Lock:** Biometrische Authentifizierung (Fingerabdruck/Face) mit Fallback auf Geräte-PIN — konfigurierbare Sperrzeit bei Inaktivität
- 🔧 **Flexible Server-Konfiguration:** PocketBase-URL zur Laufzeit konfigurierbar — per Setup-Screen, Einstellungen oder Build-Default
- 📄 **Reporting:** PDF-Berichte, CSV-/JSON-Export und ZIP-Backups
- 🛡️ **Enterprise Security:** Gehärtetes Deployment mit Security-Headern und automatischer Initialisierung

--- 

## 🔄 Sync in Kürze

Die Lager_app arbeitet nach dem **Offline-First-Prinzip**:

- Artikel werden lokal gespeichert und bleiben auch ohne Netzwerk verfügbar
- Änderungen werden später mit PocketBase synchronisiert
- Konflikte werden erkannt statt still überschrieben
- bewusste Entscheidungen wie „lokal behalten“ oder „Remote übernehmen“ bleiben geschützt
- Bilder werden separat und bandbreitenschonend abgeglichen

Anhänge werden direkt in PocketBase verwaltet und sind nicht Teil des lokalen
Offline-Artikel-Syncs.

### Was das in der Praxis bedeutet
- **schnelle lokale Nutzung** auf Mobile und Desktop
- **robustes Verhalten bei instabiler Verbindung**
- **kein blindes Überschreiben** von Änderungen
- **Recovery bei typischen Sync-Rennen**, z. B. wenn ein Create serverseitig erfolgreich war, die Antwort lokal aber fehlschlug

### Für Entwickler
Die technische Referenz zur Synchronisationslogik ist:

- 📘 **[SYNC.md](docs/SYNC.md):** Push/Pull, Konflikterkennung, Bild-Sync, Edge Cases, Regeln und Invarianten

---

## 🛠️ Schnellstart (Docker)

Für einen schnellen Testlauf in **Entwicklung/Test**:

```bash
git clone https://github.com/germanlion67/lager_app.git
cd lager_app
cp .env.example .env
docker compose up -d --build
```

**Danach erreichbar:**
- **Web-App:** `http://localhost:8081`
- **PocketBase Admin:** `http://localhost:8080/_/`

**Standard-Zugangsdaten (nur Entwicklung, sofern in `.env` nicht geändert):**

| Zugang | E-Mail | Passwort |
|---|---|---|
| PocketBase Admin | `admin@example.com` | `changeme123` |
| App Test-User | `user@lager.app` | `changeme123` |

> ℹ️ Maßgeblich sind die Werte in deiner lokalen `.env`
> (`PB_ADMIN_EMAIL`, `PB_ADMIN_PASSWORD`, `PB_TEST_USER_EMAIL`, `PB_TEST_USER_PASSWORD`).

> ⚠️ **Dev-Modus:** `PB_DEV_MODE=1` ist standardmäßig aktiv — der Login-Screen
> wird übersprungen und Auth-Regeln sind offen. In Produktion auf `0` setzen!

> ⚠️ **Sicherheitshinweis:** Diese Zugangsdaten sind nur für die lokale Entwicklung gedacht.
> Ändere sie **sofort** in Produktionsumgebungen! Siehe [DEPLOYMENT.md](DEPLOYMENT.md).

> ⚠️ **CORS:** `CORS_ALLOWED_ORIGINS=*` erlaubt standardmäßig alle Origins.
> In Produktion auf deine Domain einschränken, z. B. `https://app.deine-domain.de`.
> Siehe [DEPLOYMENT.md](DEPLOYMENT.md).

---

## 📱 Schnellstart (Server + Mobile App)

Der einfachste Weg, die Lager_app produktiv zu nutzen — **ohne Flutter-Kenntnisse**.

### 1. PocketBase starten (Docker)

```bash
git clone https://github.com/germanlion67/lager_app.git
cd lager_app
cp .env.example .env
docker compose up -d --build
```

### 2. Android-App installieren

Lade die neueste APK von der [Releases-Seite](https://github.com/germanlion67/lager_app/releases/latest) herunter und installiere sie auf deinem Android-Gerät.

### 3. App mit Server verbinden

Beim ersten Start erscheint ein Einrichtungsbildschirm:

1. **Server-URL eingeben:** `http://<IP-deines-Rechners>:8080`
2. **Verbindung testen** → grüner Haken
3. **Weiter** → Login mit den Standard-Zugangsdaten (siehe oben)

> 💡 **Tipp:** Die IP deines Rechners findest du mit `ip addr` (Linux) oder `ipconfig` (Windows).
> Verwende **nicht** `localhost` — das zeigt auf das Handy selbst.

Das war's — du kannst Artikel erfassen, scannen und synchronisieren! 🎉

> 🏢 **Für Teams / Produktion** mit SSL, Web-App, Backup und Portainer siehe [DEPLOYMENT.md](DEPLOYMENT.md).

---

## 🛠️ Schnellstart (Flutter nativ)

Für die lokale Entwicklung mit Flutter:

```bash
# Terminal 1: Backend starten (Docker)
cd lager_app
docker compose up -d

# Terminal 2: App starten
cd lager_app/app
flutter pub get
flutter run -d web-server --web-port 8888 --web-hostname 0.0.0.0
```

Dann im **Windows-Browser** öffnen: `http://localhost:8888`

Beim ersten Start erscheint ein Einrichtungsbildschirm, in dem die Server-URL eingegeben wird, z. B.:

- `http://localhost:8080`
- `http://192.168.x.x:8080`

Die URL wird lokal gespeichert und muss nicht erneut eingegeben werden.

> ⚠️ **WSL2-Nutzer:** `flutter run -d chrome` zeigt keine Bilder an (kein WebGL in WSL2).
> Nutze stattdessen den Web-Server-Modus + Windows-Browser. Siehe [DEV_SETUP.md](docs/DEV_SETUP.md).

> 💡 **Tipp:** Alternativ kann die URL weiterhin per Build-Argument vorkonfiguriert werden:

```bash
flutter run --dart-define=POCKETBASE_URL=http://localhost:8080
```

---

## 📚 Dokumentation

Um die Übersichtlichkeit zu wahren, ist die Dokumentation modular aufgebaut.

### ⚙️ Einrichtung & Betrieb
- 🖥️ **[DEV_SETUP.md](docs/DEV_SETUP.md):** Entwicklungsumgebung (WSL2, bekannte Probleme)
- 📘 **[INSTALL.md](INSTALL.md):** Detaillierte Installationsanleitung für alle Plattformen
- 🚀 **[DEPLOYMENT.md](DEPLOYMENT.md):** Produktions-Setup, Nginx Proxy Manager & SSL
- 💾 **Backups:** Produktions-Backups und Wiederherstellung sind in [DEPLOYMENT.md](DEPLOYMENT.md) dokumentiert.
- 🔑 **[ANDROID_RELEASE_KEYSTORE.md](docs/ANDROID_RELEASE_KEYSTORE.md):** Einrichtung eines stabilen Android Release-Keystores für GitHub Actions.
- 🐳 **[PORTAINER_PROD.md](docs/PORTAINER_PROD.md):** Produktionsbetrieb mit Portainer und Proxy-Setup

### 🏗️ Entwicklung & Architektur
- 📐 **[ARCHITECTURE.md](docs/ARCHITECTURE.md):** Projektstruktur, Datenmodell und Design-Entscheidungen
- 🗄️ **[DATABASE.md](docs/DATABASE.md):** Datenbank-Design, Sync-Logik, Bild- und Dokumenten-Synchronisation
- 🎨 **[THEMING.md](docs/THEMING.md):** Infos zu AppConfig, AppTheme und Design-Tokens
- 📝 **[LOGGER.md](docs/LOGGER.md):** Details zum integrierten Logging-System
- 🧪 **[TESTING.md](docs/TESTING.md):** Alle Tests beschrieben — Ziele, Abdeckung und lokaler Aufruf
- 🔄 **[SYNC.md](docs/SYNC.md):** Technische Referenz für Push/Pull, Konflikterkennung, Bild-Sync, Edge Cases und Änderungsregeln

### 📈 Projektstatus
- ✅ **[CHECKLIST.md](docs/CHECKLIST.md):** Aktueller Stand der Implementierung
- 🛠️ **[OPTIMIZATIONS.md](docs/OPTIMIZATIONS.md):** Offene Punkte und manuelle Feinschliff-Tasks

### 🤝 Mitwirken & Support
Informationen zu Code-Styles, Pull Requests und Lizenzierung findest du hier:

- 📜 **[CHANGELOG.md](CHANGELOG.md):** Versionshistorie
- 📜 **[HISTORY.md](docs/HISTORY.md):** Projekthistorie und Meilensteine
- ⚖️ **[licenses/README.md](licenses/README.md):** Überblick über Lizenz-Audit und Drittanbieter-Lizenzen

---

Entwickelt mit ❤️ von **germanlion67**
