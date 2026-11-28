# InterTaxi backend

The Render service configured by the repository root `render.yaml` runs this
Flask / Flask-SocketIO / SQLAlchemy application from `backend/`. Driver API
requests keep using the existing Firebase ID token as a Bearer token.

## Driver verification API

- `POST /api/driver/verifications` (multipart fields: `document_type`,
  `idempotency_key`, `driver_name`, `driver_phone`, `document_image`,
  `selfie_image`)
- `GET /api/driver/verification`
- `GET /api/driver/notifications`
- `POST /api/admin/login` (admin username and password; returns an expiring
  Bearer session)
- `GET /api/admin/verifications?status=pending&search=&page=1&per_page=25`
- `GET /api/admin/verifications/<id>`
- `GET /api/admin/verifications/<id>/images/document|selfie`
- `POST /api/admin/verifications/<id>/approve`
- `POST /api/admin/verifications/<id>/reject` with `{"reason":"..."}`

Driver identity comes only from the verified Firebase token. The submitted
name and phone are reviewer context from the driver's saved profile; they do
not determine account ownership. Duplicate
idempotency keys return the original record. A driver may have one pending
request, may submit again after rejection, and is blocked from driver ride
operations until the latest verification is approved. API errors use
`{"error":{"code":"...","message":"..."}}`.

Verification images are validated from their file signature and decoded image
format, limited to 8 MB and 40 megapixels, EXIF orientation corrected, then
re-encoded to JPEG so EXIF/GPS metadata is removed. Images are only available
through the authenticated admin image proxy, which returns
`Cache-Control: no-store`.

## Storage configuration

For local development, copy `.env.example` to `backend/.env`; the app loads that
ignored file automatically. Configure `DATABASE_URL` to the existing
PostgreSQL database and `FIREBASE_PROJECT_ID` to the existing Firebase project.
`VERIFICATION_STORAGE_BACKEND=local` is for development only. When
`APP_ENV=production` or deployed on Render, the API refuses submissions unless
`VERIFICATION_STORAGE_BACKEND=s3` is selected and all S3 settings are present.
The backend does not create public URLs or set public ACLs; keep the bucket
private and grant this server's credentials only the required object access.

### Cloudflare R2

Create a private bucket and an R2 API token with access to that bucket. Set the
backend environment values (not Flutter config) as follows:

```text
VERIFICATION_STORAGE_BACKEND=s3
VERIFICATION_S3_ENDPOINT=https://<ACCOUNT_ID>.r2.cloudflarestorage.com
VERIFICATION_S3_BUCKET=<private-bucket-name>
VERIFICATION_S3_REGION=auto
VERIFICATION_S3_ACCESS_KEY_ID=<R2 access key ID>
VERIFICATION_S3_SECRET_ACCESS_KEY=<R2 secret access key>
```

R2 uses an S3-compatible endpoint, with `auto` as its region value. See
[Cloudflare's S3 API documentation](https://developers.cloudflare.com/r2/get-started/s3/).

### Supabase Storage

Create a private Storage bucket, then create S3 access keys for it. Set:

```text
VERIFICATION_STORAGE_BACKEND=s3
VERIFICATION_S3_ENDPOINT=https://<PROJECT_REF>.storage.supabase.co/storage/v1/s3
VERIFICATION_S3_BUCKET=<private-bucket-name>
VERIFICATION_S3_REGION=us-east-1
VERIFICATION_S3_ACCESS_KEY_ID=<Supabase S3 access key ID>
VERIFICATION_S3_SECRET_ACCESS_KEY=<Supabase S3 secret access key>
```

See [Supabase S3 authentication](https://supabase.com/docs/guides/storage/s3/authentication)
and [S3 compatibility](https://supabase.com/docs/guides/storage/s3/compatibility).

`boto3==1.44.7` is pinned as the S3-compatible API client; the existing Pillow
and eventlet dependencies remain in `requirements.txt` for image processing
and Flask-SocketIO operation.

### Existing driver migration

The migration discovers driver Firebase UIDs from existing trip `owner_uid`
values. Trips with no `owner_uid` are counted but cannot safely be mapped from a
phone number to a Firebase account; reconcile those accounts separately before
assuming the migration covers them. First run its dry-run report, inspect the
counts, then pass `--apply` to mark discovered drivers approved and write audit
records. Missing legacy image keys remain empty; the admin image proxy returns
404 for those records.

```powershell
python backend/scripts/approve_existing_drivers.py
python backend/scripts/approve_existing_drivers.py --apply
```

Admin bearer sessions are stored as hashed tokens in the configured SQL
database, so instances sharing `DATABASE_URL` accept sessions across restarts.
Failed admin logins are rate-limited to 10 attempts for a username/IP pair per
15-minute window; counters are database-backed as well. The checked-in Render
configuration does not provision a database: set `DATABASE_URL` to a shared,
persistent PostgreSQL service. Without it, the development SQLite fallback is
local and cannot provide cross-instance or restart persistence.

Create the first administrator from a trusted shell after deployment. The
script requires environment values and refuses short passwords or duplicate
usernames; it does not print or persist the password in the repository:

```powershell
$env:ADMIN_USERNAME = 'your-admin-name'
$env:ADMIN_PASSWORD = 'a-long-unique-password-of-at-least-14-characters'
python backend/scripts/create_admin.py
Remove-Item Env:ADMIN_USERNAME
Remove-Item Env:ADMIN_PASSWORD
```

## Local backend checks

Install `backend/requirements.txt`, then run:

```powershell
python -m unittest discover -s backend -p 'test_*.py' -v
```

Run locally with `python backend/app.py`. The local SQLite fallback and
`backend/private_verifications/` are for development only. Do not commit local
database files, uploaded images, service credentials, or admin passwords.
