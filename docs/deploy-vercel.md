# Deploying the web app to Vercel with Neon and Vercel Blob

The Django app in `web/` runs on Vercel as a Python function. Vercel detects Django from `manage.py` and uses `WSGI_APPLICATION`, so the repo has no `vercel.json`. The database is Neon Postgres. Observation photos are stored in a **private** Vercel Blob store.

## How the code adapts

- **Secret key:** on Vercel (`VERCEL=1`), `DJANGO_SECRET_KEY` is required. The `.django-secret` file is only used locally.
- **Hosts:** `PROJECT4_HOST` accepts comma-separated hostnames. Vercel's `VERCEL_URL`, `VERCEL_BRANCH_URL` and `VERCEL_PROJECT_PRODUCTION_URL` are allowed automatically, along with matching CSRF origins. On Vercel, cookies are HTTPS-only.
- **Database:** settings read `PGHOST`, `PGUSER`, `PGPASSWORD`, `PGDATABASE`, `PGPORT` and `PGSSLMODE`. Connections are not reused (`CONN_MAX_AGE=0`). Server-side cursors are off so Neon's pooler (PgBouncer) works.
- **Photos:** when `BLOB_READ_WRITE_TOKEN` is set, `field.storage.VercelBlobStorage` stores photos privately. Otherwise they go to `MEDIA_ROOT`. Photos are only served through permission-checked views. Blob failures become `OSError`, so a failed upload returns the existing retryable `photo_unavailable` 503.
- **Static files:** `STATIC_ROOT=web/staticfiles`. Vercel runs `collectstatic` during the build, and WhiteNoise serves the files.
- **Upload size:** Vercel rejects request bodies over 4.5 MB. The phone app resizes photos to 1800 px at quality 85, which stays well under that.

## One-time setup

1. **Neon:** in the Vercel project, open Storage, then Create / Connect, then Neon. This injects the `PG*` variables using the pooled host. Choose a region near your Vercel function region.
2. **Blob:** open Storage, then Create, then Blob, and set access to **Private**. Access can't be changed later. Connect it to the project; this injects `BLOB_READ_WRITE_TOKEN`.
3. **Project settings:** set Root Directory to `web`. Python comes from `web/.python-version` (3.12).
4. **Environment variables:** add
   - `DJANGO_SECRET_KEY`, created with `python -c "from django.core.management.utils import get_random_secret_key as g; print(g())"`
   - `PGSSLMODE=require`
   - `PROJECT4_HOST`, only for a custom domain
5. Deploy.

## Migrations (after each deploy that adds migrations)

Run these locally against Neon's **direct** (non-pooler) host:

```powershell
cd web
$env:PGHOST="ep-xxxx.<region>.aws.neon.tech"; $env:PGUSER="..."; $env:PGPASSWORD="..."
$env:PGDATABASE="neondb"; $env:PGSSLMODE="require"
.venv\Scripts\python manage.py migrate
.venv\Scripts\python manage.py createsuperuser
```

To seed demo photos into Blob, also set `$env:BLOB_READ_WRITE_TOKEN` (copy it from the Blob store's settings) and run `manage.py seed_full_demo`.

## Checks

- Open `/admin/login/`, then the review page, and confirm a photo thumbnail loads.
- On the phone app, set the API base URL to the production domain and sync an observation that has a photo.
- In Vercel, open Deployments, then Functions, then Logs. `DisallowedHost` means a missing host. A connection error means `PGSSLMODE` or the wrong host.
