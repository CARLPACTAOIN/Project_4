# Linang: Field Data Collection and Farm Monitoring

Linang is an offline-first Flutter Android app with a Django web workspace. Enumerators and farm operators record work in the field without a signal. Their phones sync through Django REST Framework to PostgreSQL, and administrators review and report on the records.

| Folder | Contents |
| --- | --- |
| `web/` | Django project, REST API, review workspace, reports, migrations and tests |
| `mobile_app/` | Flutter Android app |
| `docs/` | Design documents |

## Documents

- [Scope, problem statement and objectives](docs/scope.md)
- [Use cases](docs/use-cases.md)
- [Architecture](docs/architecture.md)
- [ERD and data dictionary](docs/data-model.md)
- [API endpoints](docs/api.md), with Swagger UI at `/api/docs/` on a running server
- [Reports](docs/reports.md) and [glossary](GLOSSARY.md)

## Run the server

Requires Python 3.12 or later and PostgreSQL. In PowerShell:

```powershell
cd web
python -m venv .venv
.venv\Scripts\python -m pip install -r requirements.txt
Copy-Item .env.example .env     # skip if .env exists, then fill in the values
createdb -U postgres project4   # skip if it exists
.venv\Scripts\python manage.py migrate
.venv\Scripts\python manage.py createsuperuser
.venv\Scripts\waitress-serve --listen=127.0.0.1:8000 config.wsgi:application
```

Open <http://127.0.0.1:8000>. Phones connect over HTTPS, for example with `ngrok http 8000`. Set `PROJECT4_HOST` to the tunnel's hostname.

## Load the demonstration data

The seed command adds 48 fictional farms with crops, observations, photos, activities and harvests. Use a separate database:

```powershell
$env:PGDATABASE = "project4_demo"
$env:PROJECT4_MEDIA_ROOT = "media/demo"
$env:PROJECT4_DEMO_PASSWORD = "<a strong password>"
createdb -U postgres project4_demo   # skip if it exists
.venv\Scripts\python manage.py migrate
.venv\Scripts\python manage.py seed_full_demo --confirm-database project4_demo
```

Sign in as `demo.admin` on the web, `demo.ana.reyes` (enumerator) or `demo.ramon.cruz` (operator) on the phone, with that password. Start the server from the same window so it uses the demo database.

## Build the Android app

```powershell
cd mobile_app
flutter build apk --release --dart-define=API_ORIGIN=https://your-host
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. It is signed with the Flutter debug key, which is suitable for evaluation but not for store release.

## Test

```powershell
cd web
.venv\Scripts\python manage.py test                                      # in-memory SQLite
$env:PROJECT4_TEST_POSTGRES = "1"; .venv\Scripts\python manage.py test   # temporary PostgreSQL database
cd ..\mobile_app
flutter analyze
flutter test
```
