# 🏷️ Image-Tagging-Strategie — Lager_app  

**Geprüft gegen:** ci.yml, docker-build-push_manuell.yml, release.yml, docker-compose.prod.yml  

---

## Übersicht  

Der manuell gestartete Release-Workflow baut und veröffentlicht Web- und
PocketBase-Images selbst. Der separate manuelle Docker-Workflow kann zusätzlich
Images für einen gewählten Git-Ref bauen.

Die aktuelle App-Version und Buildnummer stehen in
[`app/pubspec.yaml`](../app/pubspec.yaml). Die folgenden Versionen sind Beispiele.
Das `+` der Flutter-Buildnummer ist kein gültiges Docker-Tag-Zeichen; Release-
Image-Tags werden aus dem Git-Tag ohne `v`-Präfix und Buildnummer abgeleitet.

---

## 📦 Verfügbare Images  

| Image | Registry-Pfad |  
|---|---|  
| Flutter Web (Caddy) | `ghcr.io/germanlion67/lager_app_web:<tag>` |  
| PocketBase Backend | `ghcr.io/germanlion67/lager_app_pocketbase:<tag>` |  

---

## 🎯 Tagging-Schema  

### Wie Tags entstehen  

Tags werden durch `docker/metadata-action` generiert. Die beiden Workflows
verwenden unterschiedliche Eingaben und Regeln:

#### Auslösung via `workflow_dispatch` auf einem Branch  
Branch: harding/v1.0.0  
→ Tag: harding-v1.0.0 (Slashes → Bindestriche)  

Branch: main  
→ Tag: main  
→ Tag: latest (nur auf Default-Branch)  

#### Release-Workflow
Der Release-Workflow erstellt den Git-Tag aus der geprüften Version und baut
beide Images anhand dieses Tags:

Git-Tag: v1.0.0  
→ Tag: 1.0.0 (semver, ohne "v")  
→ Tag: 1.0 (major.minor)  
→ Tag: 1 (major)  
→ Tag: latest (im Release-Workflow immer gesetzt)

Der separate Docker-Workflow erzeugt Semver-Tags nur bei Ausführung auf einem
passenden Git-Tag-Ref; bei Ausführung auf `main` entstehen stattdessen `main`
und `latest`.

### Vollständige Tag-Tabelle  

| Tag-Format | Beispiel | Wann erzeugt | Verwendung |  
|---|---|---|---|  
| `<major>.<minor>.<patch>` | `1.0.0` | Release-Workflow oder manueller Docker-Workflow auf passendem Git-Tag | **Empfohlen für Produktion** |
| `<major>.<minor>` | `1.0` | Release-Workflow oder manueller Docker-Workflow auf passendem Git-Tag | Rolling Patch-Updates |
| `<major>` | `1` | Release-Workflow oder manueller Docker-Workflow auf passendem Git-Tag | Rolling Minor/Patch-Updates |
| `latest` | `latest` | Jeder Release; beim separaten Docker-Workflow nur auf dem Default-Branch | Veränderlicher Tag |
| `<branch-name>` | `harding-v1.0.0` | workflow_dispatch auf Branch | Branch-Testing |  

> ℹ️ **Kein SHA-Tag:** Die aktuelle Konfiguration erzeugt keinen `<branch>-<sha>`-Tag.  
> Nur der Branch-Name wird als Tag verwendet.  

---

## 🔄 Workflow-Übersicht  

````
┌─────────────────────────────────────────────────────────────┐
│ ci.yml │
│ Trigger: push/PR auf main │
│ ├── test (analyze + flutter test) │
│ └── build-web-verify (WASM-Build + Artefakt-Prüfung) │
│ ⚠️ Kein Docker-Build, kein Image-Push │
└─────────────────────────────────────────────────────────────┘
````

````
┌─────────────────────────────────────────────────────────────┐
│ release.yml │
│ Trigger: workflow_dispatch (Version eingeben) │
│ ├── create-tag → Git-Tag v1.0.0 erstellen │
│ ├── test │
│ ├── build-android │
│ ├── build-windows │
│ ├── build-linux │
│ ├── build-docker-web + build-docker-pocketbase → GHCR │
│ └── create-release → GitHub Release + Release Notes │
│ create-release wartet auch auf beide Docker-Builds │
└─────────────────────────────────────────────────────────────┘
````

````
┌─────────────────────────────────────────────────────────────┐
│ docker-build-push_manuell.yml │
│ Trigger: workflow_dispatch (manuell, separat!) │
│ ├── build-and-push-web → ghcr.io lager_app_web │
│ └── build-and-push-pocketbase → ghcr.io lager_app_pocketbase │
│ ℹ️ Separater Docker-Build für den gewählten Git-Ref │
└─────────────────────────────────────────────────────────────┘
````

````
┌─────────────────────────────────────────────────────────────┐
│ flutter-maintenance.yml │
│ Trigger: Montags 04:00 UTC + workflow_dispatch │
│ ├── verify (analyze, test, APK debug, Linux debug) │
│ └── windows-build │
│ ℹ️ Kein Deployment, nur Qualitätssicherung │
└─────────────────────────────────────────────────────────────┘
````

---

## ✅ Korrekter Release-Ablauf

```bash
# Schritt 1: Branch in main mergen (PR erstellen und mergen)
# → ci.yml läuft automatisch (test + build-web-verify)

# Schritt 2: release.yml manuell auslösen
# GitHub → Actions → "Release - Build and Deploy" → Run workflow
# Beispiel: Version 1.0.0 eingeben, passend zu app/pubspec.yaml
# → Git-Tag v1.0.0 wird erstellt
# → GitHub Release mit APK/Windows/Linux wird erstellt
# → Web- und PocketBase-Images werden gebaut und gepusht
# → ghcr.io/germanlion67/lager_app_web:1.0.0
# → ghcr.io/germanlion67/lager_app_web:1.0
# → ghcr.io/germanlion67/lager_app_web:1
# → ghcr.io/germanlion67/lager_app_web:latest

# Schritt 3: Image verifizieren
docker pull ghcr.io/germanlion67/lager_app_web:1.0.0

# Schritt 4: Portainer Stack aktualisieren
# VERSION=1.0.0 in .env.production setzen → Pull and redeploy
```

Der separate Workflow `docker-build-push_manuell.yml` ist dafür nicht nötig.
Er kann bei Bedarf unabhängig für einen Branch oder Tag gestartet werden.
Der Release-Tag wird vor den Tests erstellt; bei späterem Fehler können bereits
Images veröffentlicht sein. Hinweise zum Wiederanlauf stehen in
[how_do_Release_Workflow.md](../.github/how_do_Release_Workflow.md).

---

## 🚀 Deployment mit docker-compose.prod.yml

### Voraussetzung: .env.production

```dotenv
# .env.production
DOCKER_REGISTRY=ghcr.io
DOCKER_USERNAME=germanlion67
VERSION=1.0.0

POCKETBASE_URL=https://api.deine-domain.de
PB_ADMIN_EMAIL=admin@deine-domain.de
PB_ADMIN_PASSWORD=sicheres-passwort-hier
CORS_ALLOWED_ORIGINS=https://app.deine-domain.de

BACKUP_ENABLED=true
BACKUP_CRON=0 3 * * *
BACKUP_KEEP_DAYS=7
BACKUP_NOTIFY=none
TZ=Europe/Berlin
```

In `docker-compose.prod.yml` steuert `VERSION` das Web-Image; PocketBase
verwendet dort unabhängig davon den Tag `latest`.

### Stack starten

```bash
docker compose -f docker-compose.prod.yml --env-file .env.production up -d
```

--- 

### Netzwerk-Architektur

```
Internet
    │
    ▼
Nginx Proxy Manager  :80 / :443   ← Einziger öffentlicher Eingang
    │                  :81 → 127.0.0.1 (Admin UI, nur lokal)
    ├──→ lager_frontend  :8081    (expose, nicht direkt erreichbar)
    │
    └──→ pocketbase      :8080    (expose, nicht direkt erreichbar)
              │
              └──→ lager_backup              (kein Port, nur intern)
```

### URL ändern ohne Rebuild

```bash
# 1. .env.production bearbeiten
nano .env.production   # POCKETBASE_URL anpassen

# 2. App-Container mit neuer Umgebung neu erstellen (kein Image-Rebuild nötig)
docker compose -f docker-compose.prod.yml --env-file .env.production up -d app
```

### Update auf neue Version
```bash
# 1. VERSION in .env.production setzen
sed -i 's/VERSION=1.0.0/VERSION=1.0.1/' .env.production

# 2. Image pullen
docker compose -f docker-compose.prod.yml --env-file .env.production pull app

# 3. Container neu starten
docker compose -f docker-compose.prod.yml --env-file .env.production up -d app

# 4. Verifizieren
docker compose -f docker-compose.prod.yml ps
curl https://deine-domain.de/

# 5. Bei Problemen: Rollback
sed -i 's/VERSION=1.0.1/VERSION=1.0.0/' .env.production
docker compose -f docker-compose.prod.yml --env-file .env.production up -d app
```

## 📦 GHCR — Authentifizierung und Image-Verwaltung
```bash
# Login (nur nötig wenn Image privat)
echo $GITHUB_TOKEN | docker login ghcr.io -u germanlion67 --password-stdin

# Verfügbare Tags auflisten
curl -H "Authorization: ******" \
  "https://ghcr.io/v2/germanlion67/lager_app_web/tags/list" | jq

# Laufende Version prüfen
docker inspect lager_frontend | jq '.[0].Config.Labels'
docker ps --format "table {{.Names}}\t{{.Image}}"
```

---

## 🔍 Troubleshooting

### Image nicht gefunden
```bash
# 1. Prüfen ob Image existiert
docker pull ghcr.io/germanlion67/lager_app_web:1.0.0

# 2. Release-Workflow und beide Docker-Build-Jobs auf Erfolg prüfen.
#    Beim separaten Docker-Workflow prüfen, ob der passende Tag-Ref gewählt war.

# 3. Wenn Authentifizierungsfehler: Image ist privat
#    → GitHub → Packages → lager_app_web → Visibility → Public
#    ODER: Registry-Credentials in Portainer hinterlegen
```

### Falscher Tag im Stack

```bash
# ❌ Funktioniert nicht (+ ist kein gültiges Docker-Tag-Zeichen)
image: ghcr.io/germanlion67/lager_app_web:v1.0.0+78

# ✅ Korrekt
image: ghcr.io/germanlion67/lager_app_web:1.0.0

# ✅ Oder über .env.production
image: ${DOCKER_REGISTRY}/${DOCKER_USERNAME}/lager_app_web:${VERSION}
# mit VERSION=1.0.0
```

### CI läuft nicht auf Feature-Branches

`ci.yml` ist auf `main` und PRs gegen `main` beschränkt:

```yaml
on:
  push:
    branches: [main]
  pull_request:
    branches: [main]
```
Auf `harding/v1.0.0` läuft CI nicht automatisch — erst nach dem Merge in `main`.

---

## ✅ Release-Checkliste

### Vorbereitung
  [ ] Version in pubspec.yaml gesetzt (z.B. 1.0.0+78)
  [ ] CHANGELOG.md aktualisiert
  [ ] Branch in main gemergt (PR)
  [ ] ci.yml auf main grün ✅

### Release erstellen
  [ ] release.yml ausgelöst (Version: 1.0.0)
      → Git-Tag v1.0.0 erstellt
      → Web- und PocketBase-Images gebaut und gepusht
      → GitHub Release mit APK/Windows/Linux vorhanden

### Docker-Images prüfen
      → lager_app_web:1.0.0 in GHCR vorhanden
      → lager_app_pocketbase:1.0.0 in GHCR vorhanden
  [ ] docker pull ghcr.io/germanlion67/lager_app_web:1.0.0 ✅

### Deployment
  [ ] VERSION=1.0.0 in .env.production gesetzt
  [ ] Portainer Stack: Pull and redeploy
  [ ] Healthchecks grün (nginx-proxy-manager, pocketbase, app)
  [ ] https://deine-domain.de/ erreichbar ✅
  [ ] Lighthouse-Score geprüft (Referenz: LIGHTHOUSE.md)

---

## 🛠️ Offene Punkte (TODOs)

### Backup-Service auf vorgebautes Image umstellen

Problem: `docker-compose.prod.yml` baut den Backup-Service lokal:

```yaml
backup:
  build:
    context: ./server/backup
    dockerfile: Dockerfile
```
Das widerspricht dem Prinzip "keine lokalen Build-Tools auf dem Produktionsserver"
und verlängert den Stack-Start.

Lösung: Backup-Image in `docker-build-push_manuell.yml` bauen und pushen:

```yaml
# In docker-build-push_manuell.yml ergänzen:
build-and-push-backup:
  # analog zu build-and-push-pocketbase
  # image: ghcr.io/germanlion67/lager_app_backup:<tag>
```

### ci.yml auf Feature-Branches erweitern (optional)

Problem: CI läuft nicht auf `harding/*`-Branches — Fehler werden erst nach
dem Merge in `main` sichtbar.

Lösung:
```yaml
on:
  push:
    branches: [main, 'harding/**', 'feature/**']
  pull_request:
    branches: [main]
```

### `v`-Präfix im Git-Tag mit Docker-Tag harmonisieren

Unterschied: Der Git-Tag lautet beispielsweise `v1.0.0`, der Docker-Tag
`1.0.0` (ohne `v` und Buildnummer). Die Release Notes verweisen derzeit auf
den Docker-Tag ohne Präfix.

Lösung A: `metadata-action` mit v-Präfix konfigurieren:
```yaml
tags: |
  type=semver,pattern=v{{version}}   # → v1.0.0
```
Lösung B: Dokumentation und Release Notes konsequent auf `1.0.0` (ohne v)
vereinheitlichen.

---

## 📚 Weiterführende Dokumentation


1. [CHANGELOG.md](../CHANGELOG.md)
2. [LIGHTHOUSE-Bericht](LIGHTHOUSE.md)
3. [H-004/H-005 Maßnahmen](OPTIMIZATIONS.md)
4. [Erstinstallation](../INSTALL.md)
5. [GitHub Releases](https://github.com/germanlion67/lager_app/releases)
6. [Alle Images](https://github.com/germanlion67?tab=packages)
7. [Support](https://github.com/germanlion67/lager_app/issues)
