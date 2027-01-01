"""Flask-SocketIO backend for the InterTaxi real-time taxi application.

Drivers post trips (announcements) which are stored in SQLite and broadcast
to all connected passengers. Passengers can search active trips and book
seats on them.

Run with:
    python app.py
"""

import eventlet
eventlet.monkey_patch()
import io
import json
import os
import logging
import hashlib
import hmac
import secrets
import shutil
import threading
import tempfile
import uuid
import warnings
from datetime import datetime, timedelta, timezone
from functools import wraps
from flask import Flask, request, render_template, render_template_string, send_from_directory, send_file, g, Response
from flask_cors import CORS
from dotenv import load_dotenv
from flask_socketio import SocketIO, emit, join_room
from sqlalchemy import MetaData, Table, inspect, text, update
from sqlalchemy.exc import IntegrityError
from models import (
    AvatarImage, CarImage,
    db, Trip, Booking, Earning, Review, UserProfile, DriverVerification, DriverNotification,
    VerificationAuditLog, AdminAccount, AdminSession, AdminLoginAttempt,
    VerificationSubmissionAttempt, RouteAlert, SEAT_CODES, seat_usage,
    FavoriteDriver, driver_rating,
    DriverStat, driver_record, UserBlock, UserReport, is_blocked,
    pickup_time, same_place, trip_part,
)
from PIL import Image, ImageOps, UnidentifiedImageError
from storage import create_verification_storage

# ---------------------------------------------------------------------------
# App & DB setup
# ---------------------------------------------------------------------------
app = Flask(__name__)
basedir = os.path.abspath(os.path.dirname(__file__))
ADMIN_PANEL_ROOT = os.path.join(basedir, 'admin_panel')
load_dotenv(os.path.join(basedir, '.env'))

ADMIN_AUTH_DISABLED = os.environ.get('ADMIN_AUTH_DISABLED') == '1'
if ADMIN_AUTH_DISABLED and (
        'RENDER' in os.environ
        or os.environ.get('FLASK_ENV', '').strip().lower() == 'production'
        or os.environ.get('APP_ENV', '').strip().lower() == 'production'):
    raise RuntimeError(
        'ADMIN_AUTH_DISABLED=1 is for local development only and cannot be '
        'used when RENDER or production environment settings are present.'
    )

# Prefer DATABASE_URL (e.g. Render PostgreSQL) so data survives redeploys on
# the ephemeral Render filesystem; fall back to a local SQLite file.
database_url = os.environ.get('DATABASE_URL', '').strip()
if database_url.startswith('postgres://'):
    # Older SQLAlchemy versions reject the `postgres://` scheme.
    database_url = database_url.replace('postgres://', 'postgresql://', 1)
app.config['SQLALCHEMY_DATABASE_URI'] = database_url or (
    'sqlite:///' + os.path.join(basedir, 'intertaxi-local.db')
)
# A hosted database closes idle connections; test one before using it.
app.config['SQLALCHEMY_ENGINE_OPTIONS'] = {'pool_pre_ping': True}
app.config['SQLALCHEMY_TRACK_MODIFICATIONS'] = False
app.config['MAX_CONTENT_LENGTH'] = 25 * 1024 * 1024
CORS(app)
UPLOAD_ROOT = os.path.realpath(os.environ.get('UPLOAD_ROOT', os.path.join(basedir, 'uploads')))
MAX_TRIP_PHOTO_BYTES = 8 * 1024 * 1024
MAX_VERIFICATION_IMAGE_BYTES = 8 * 1024 * 1024
MAX_VERIFICATION_IMAGE_PIXELS = 40_000_000
VERIFICATION_STORAGE_ROOT = os.path.realpath(os.environ.get(
    'VERIFICATION_STORAGE_ROOT', os.path.join(basedir, 'private_verifications')
))
ADMIN_SESSION_HOURS = 8

if os.path.commonpath((UPLOAD_ROOT, VERIFICATION_STORAGE_ROOT)) in {
    UPLOAD_ROOT, VERIFICATION_STORAGE_ROOT,
}:
    raise RuntimeError('Verification storage must be outside the public upload directory.')


def _verification_storage():
    storage_env = dict(os.environ)
    storage_env['VERIFICATION_STORAGE_ROOT'] = VERIFICATION_STORAGE_ROOT
    return create_verification_storage(storage_env)


@app.after_request
def standardize_api_error_response(response):
    """Return one error envelope for REST failures, including legacy routes."""
    if not request.path.startswith('/api/') or response.status_code < 400:
        return response
    body = response.get_json(silent=True)
    if isinstance(body, dict) and isinstance(body.get('error'), dict):
        return response
    message = 'Request failed.'
    if isinstance(body, dict):
        raw_message = body.get('error') or body.get('message')
        if isinstance(raw_message, str) and raw_message.strip():
            message = raw_message
    elif response.status_code == 404:
        message = 'Resource not found.'
    payload = {'error': {'code': 'REQUEST_FAILED', 'message': message}}
    return app.response_class(
        json.dumps(payload), status=response.status_code,
        mimetype='application/json',
    )

db.init_app(app)


def create_tables():
    """Create tables if they do not exist (idempotent).

    Runs at import time so it also executes under gunicorn (`app:app`),
    not only via `python app.py`.
    """
    with app.app_context():
        db.create_all()
        existing_columns = {
            column['name']
            for column in inspect(db.engine).get_columns('trips')
        }
        if 'duration_minutes' not in existing_columns:
            db.session.execute(
                text(
                    "ALTER TABLE trips "
                    "ADD COLUMN duration_minutes INTEGER DEFAULT 0 NOT NULL"
                )
            )
            db.session.commit()
        new_columns = {
            'car_brand': "VARCHAR(80) NULL",
            'car_model': "VARCHAR(80) NULL",
            'car_color': "VARCHAR(40) NULL",
            'car_plate': "VARCHAR(40) NULL",
            'car_photo_front': "VARCHAR(512) NULL",
            'car_photo_rear': "VARCHAR(512) NULL",
            'car_photo_side': "VARCHAR(512) NULL",
            'car_thumb_front': "VARCHAR(512) NULL",
            'car_thumb_rear': "VARCHAR(512) NULL",
            'car_thumb_side': "VARCHAR(512) NULL",
            'owner_uid': "VARCHAR(128) NULL",
            'women_families': 'BOOLEAN DEFAULT FALSE NOT NULL',
            'parcel_price': 'INTEGER DEFAULT 0 NOT NULL',
            'street_passengers': 'INTEGER DEFAULT 0 NOT NULL',
            'stops': "TEXT DEFAULT '' NOT NULL",
            'started_at': "TIMESTAMP NULL",
            'completed_at': "TIMESTAMP NULL",
        }
        for column_name, definition in new_columns.items():
            if column_name not in existing_columns:
                db.session.execute(
                    text(
                        f'ALTER TABLE trips ADD COLUMN '
                        f'{column_name} {definition}'
                    )
                )
        db.session.commit()
        earning_columns = {
            column['name']
            for column in inspect(db.engine).get_columns('earnings')
        }
        for column_name, definition in {
            'seats': 'INTEGER DEFAULT 0 NOT NULL',
            'price_per_seat': 'INTEGER DEFAULT 0 NOT NULL',
        }.items():
            if column_name not in earning_columns:
                db.session.execute(text(
                    f'ALTER TABLE earnings ADD COLUMN {column_name} {definition}'
                ))
        db.session.commit()
        verification_columns = {
            column['name']
            for column in inspect(db.engine).get_columns('driver_verifications')
        }
        for column_name, definition in {
            'driver_name': "VARCHAR(128) DEFAULT '' NOT NULL",
            'driver_phone': "VARCHAR(32) DEFAULT '' NOT NULL",
        }.items():
            if column_name not in verification_columns:
                db.session.execute(text(
                    f'ALTER TABLE driver_verifications ADD COLUMN '
                    f'{column_name} {definition}'
                ))
        db.session.commit()
        if db.engine.dialect.name == 'sqlite':
            trip_info = db.session.execute(text('PRAGMA table_info(trips)')).fetchall()
            nullable_car_columns = {'car_brand', 'car_model', 'car_color', 'car_plate'}
            if any(row[1] in nullable_car_columns and row[3] for row in trip_info):
                bind = db.engine
                existing_trip = Table('trips', MetaData(), autoload_with=bind)
                migration_metadata = MetaData()
                migration_name = 'trips_nullable_migration'
                if inspect(bind).has_table(migration_name):
                    Table(migration_name, MetaData(), autoload_with=bind).drop(bind)
                migrated_trip = existing_trip.to_metadata(
                    migration_metadata,
                    name=migration_name,
                )
                for column_name in nullable_car_columns:
                    migrated_trip.c[column_name].nullable = True
                for index in tuple(migrated_trip.indexes):
                    migrated_trip.indexes.remove(index)
                migrated_trip.create(bind)
                quote = bind.dialect.identifier_preparer.quote
                column_names = [column.name for column in existing_trip.columns]
                quoted_columns = ', '.join(quote(name) for name in column_names)
                schema_objects = db.session.execute(
                    text(
                        "SELECT sql FROM sqlite_master "
                        "WHERE tbl_name = 'trips' "
                        "AND type IN ('index', 'trigger') AND sql IS NOT NULL"
                    )
                ).scalars().all()
                db.session.commit()
                with bind.begin() as connection:
                    connection.execute(
                        text(
                            f'INSERT INTO {quote(migration_name)} ({quoted_columns}) '
                            f'SELECT {quoted_columns} FROM {quote("trips")}'
                        )
                    )
                    connection.execute(text('DROP TABLE trips'))
                    connection.execute(
                        text(
                            f'ALTER TABLE {quote(migration_name)} '
                            f'RENAME TO {quote("trips")}'
                        )
                    )
                    for schema_sql in schema_objects:
                        connection.execute(text(schema_sql))
        if db.engine.dialect.name == 'postgresql':
            trip_columns = {
                column['name']: column
                for column in inspect(db.engine).get_columns('trips')
            }
            for column_name in ('car_brand', 'car_model', 'car_color', 'car_plate'):
                if not trip_columns[column_name]['nullable']:
                    db.session.execute(
                        text(
                            f'ALTER TABLE trips ALTER COLUMN {column_name} '
                            'DROP NOT NULL'
                        )
                    )
        booking_columns = {
            'status': "VARCHAR(16) DEFAULT 'pending' NOT NULL",
            'decision_message': "VARCHAR(255) DEFAULT '' NOT NULL",
            'driver_message': "VARCHAR(500) DEFAULT '' NOT NULL",
            'requested_seats': "INTEGER DEFAULT 1 NOT NULL",
            'seat_price': "INTEGER DEFAULT 0 NOT NULL",
            'pickup': "VARCHAR(16) DEFAULT '' NOT NULL",
            'seats': "VARCHAR(128) DEFAULT '' NOT NULL",
            'kind': "VARCHAR(8) DEFAULT 'seat' NOT NULL",
            'parcel_description': "VARCHAR(200) DEFAULT '' NOT NULL",
            'receiver_name': "VARCHAR(128) DEFAULT '' NOT NULL",
            'receiver_phone': "VARCHAR(32) DEFAULT '' NOT NULL",
            'cancel_reason': "VARCHAR(16) DEFAULT '' NOT NULL",
            'no_show': 'BOOLEAN DEFAULT FALSE NOT NULL',
            'lost_item': "VARCHAR(200) DEFAULT '' NOT NULL",
            'lost_item_status': "VARCHAR(10) DEFAULT '' NOT NULL",
            'passenger_uid': 'VARCHAR(128) NULL',
            'hidden_for_driver': 'BOOLEAN DEFAULT FALSE NOT NULL',
            'hidden_for_passenger': 'BOOLEAN DEFAULT FALSE NOT NULL',
        }
        booking_existing = {
            column['name']
            for column in inspect(db.engine).get_columns('bookings')
        }
        for column_name, definition in booking_columns.items():
            if column_name not in booking_existing:
                db.session.execute(
                    text(
                        f'ALTER TABLE bookings ADD COLUMN '
                        f'{column_name} {definition}'
                    )
                )
        profile_existing = {
            column['name']
            for column in inspect(db.engine).get_columns('user_profiles')
        }
        for column_name in ('avatar_url', 'push_token'):
            if column_name not in profile_existing:
                db.session.execute(
                    text(
                        f'ALTER TABLE user_profiles ADD COLUMN '
                        f'{column_name} VARCHAR(512) NULL'
                    )
                )
        for column_name, definition in {
            'first_name': 'VARCHAR(128) NULL', 'last_name': 'VARCHAR(128) NULL',
            'phone': 'VARCHAR(32) NULL', 'birth_year': 'VARCHAR(8) NULL',
            'gender': 'VARCHAR(32) NULL', 'role': 'VARCHAR(16) NULL',
            'registration_step': 'VARCHAR(32) NULL',
        }.items():
            if column_name not in profile_existing:
                db.session.execute(text(
                    f'ALTER TABLE user_profiles ADD COLUMN {column_name} {definition}'
                ))
        db.session.commit()


create_tables()

# Роҳи асосии сервер, то дар браузер хатогӣ надиҳад
@app.route('/')
def home():
    return {"status": "online", "message": "InterTaxi Backend is running!"}, 200


@app.route('/admin')
def admin_panel_root():
    return send_from_directory(ADMIN_PANEL_ROOT, 'index.html')


@app.route('/admin/')
def admin_panel_index():
    return send_from_directory(ADMIN_PANEL_ROOT, 'index.html')


@app.route('/admin/<path:filename>')
def admin_panel_asset(filename):
    return send_from_directory(ADMIN_PANEL_ROOT, filename)

socketio = SocketIO(app, cors_allowed_origins='*', async_mode='eventlet')

logging.basicConfig(level=logging.INFO, format='%(asctime)s [%(levelname)s] %(message)s')
logger = logging.getLogger(__name__)


def _firebase_uid_for_token(token):
    """Verify a Firebase ID token using Google's public signing certificates.

    This checks the token signature and Firebase project audience without
    requiring a service-account credential on the backend.
    """
    from google.auth.transport.requests import Request
    from google.oauth2 import id_token

    project_id = os.environ.get('FIREBASE_PROJECT_ID', 'intertaxi-5b711')
    claims = id_token.verify_firebase_token(
        token, Request(), audience=project_id
    )
    uid = str(claims.get('sub', '')).strip()
    if not uid:
        raise ValueError('Firebase token has no uid')
    return uid


def _firebase_uid_from_request():
    authorization = request.headers.get('Authorization', '')
    scheme, _, token = authorization.partition(' ')
    if scheme.lower() != 'bearer' or not token.strip():
        logger.warning(
            'Firebase authentication rejected: missing or malformed Bearer header.'
        )
        return None, ({'ok': False, 'error': 'Барои идома ворид шавед'}, 401)
    try:
        return _firebase_uid_for_token(token.strip()), None
    except ImportError as error:
        logger.error(
            'Firebase token verification unavailable; dependency import failed (%s).',
            type(error).__name__,
        )
        return None, ({'ok': False, 'error': 'Санҷиши ҳисоб дастрас нест'}, 503)
    except Exception as error:
        logger.warning(
            'Firebase ID token verification failed; check token expiry, '
            'FIREBASE_PROJECT_ID, and Google certificate connectivity '
            '(error type: %s).',
            type(error).__name__,
        )
        return None, ({'ok': False, 'error': 'Иҷозат нест'}, 401)


def _firebase_admin_ready():
    """Start the Firebase Admin SDK. False without a service account."""
    import firebase_admin
    from firebase_admin import credentials

    try:
        firebase_admin.get_app()
    except ValueError:
        service_account = os.environ.get('FIREBASE_SERVICE_ACCOUNT_JSON', '').strip()
        if not service_account:
            return False
        firebase_admin.initialize_app(
            credentials.Certificate(json.loads(service_account))
        )
    return True


def _delete_firebase_user(uid):
    """Delete the sign-in account. True when it no longer exists."""
    try:
        if not _firebase_admin_ready():
            return False
        from firebase_admin import auth

        try:
            auth.delete_user(uid)
        except auth.UserNotFoundError:
            pass
        return True
    except Exception as error:
        logger.warning(
            'Could not delete a Firebase user (error type: %s).', type(error).__name__,
        )
        return False


def send_push(user_id, title, body, data=None):
    profile = db.session.get(UserProfile, str(user_id)) if user_id else None
    if profile is None or not profile.push_token:
        return False
    try:
        if not _firebase_admin_ready():
            return False
        from firebase_admin import messaging

        messaging.send(messaging.Message(
            token=profile.push_token,
            notification=messaging.Notification(title=title, body=body),
            data={str(key): str(value) for key, value in (data or {}).items()},
            android=messaging.AndroidConfig(
                priority='high',
                notification=messaging.AndroidNotification(channel_id='intertaxi'),
            ),
        ))
        return True
    except Exception:
        logger.warning('Could not send push notification.')
        return False


def _tajik_notification_reason(reason):
    """Keep admin supplied Latin text out of Tajik-only push notifications."""
    import unicodedata
    return ''.join(
        character for character in str(reason or '')
        if not unicodedata.name(character, '').startswith('LATIN ')
    ).strip()


def _api_error(code, message, status):
    return {'error': {'code': code, 'message': message}}, status


def _verification_status_for(driver_id):
    return DriverVerification.query.filter_by(driver_id=driver_id).order_by(
        DriverVerification.created_at.desc(), DriverVerification.id.desc()
    ).first()


def _driver_is_approved(driver_id):
    latest = _verification_status_for(driver_id)
    return latest is not None and latest.status == 'approved'


def _driver_eligibility_error(driver_id):
    if not _driver_is_approved(driver_id):
        return _api_error(
            'DRIVER_VERIFICATION_REQUIRED',
            'Барои ин амал тасдиқи ронанда лозим аст.',
            403,
        )
    return None


def _password_hash(password, salt=None):
    salt_bytes = salt or secrets.token_bytes(16)
    result = hashlib.scrypt(
        password.encode('utf-8'), salt=salt_bytes, n=2**14, r=8, p=1,
        dklen=64,
    )
    return f"scrypt$16384$8$1${salt_bytes.hex()}${result.hex()}"


def _password_matches(password, encoded):
    try:
        algorithm, n, r, p, salt_hex, expected_hex = encoded.split('$')
        if algorithm != 'scrypt':
            return False
        actual = hashlib.scrypt(
            password.encode('utf-8'), salt=bytes.fromhex(salt_hex),
            n=int(n), r=int(r), p=int(p), dklen=64,
        )
        return hmac.compare_digest(actual.hex(), expected_hex)
    except (ValueError, TypeError):
        return False


def _sync_admin_from_env():
    """Make ADMIN_USERNAME / ADMIN_PASSWORD from the server settings work.

    Creates the account, or replaces its password and signs its sessions out,
    so that a forgotten password is reset without a server shell.
    """
    username = os.environ.get('ADMIN_USERNAME', '').strip()
    password = os.environ.get('ADMIN_PASSWORD', '')
    if not username or not password:
        return
    if len(username) > 120 or len(password) < 14:
        logger.warning('ADMIN_PASSWORD ignored: use at least 14 characters.')
        return
    with app.app_context():
        account = AdminAccount.query.filter_by(username=username).first()
        if account is None:
            db.session.add(AdminAccount(
                username=username, password_hash=_password_hash(password),
            ))
        elif _password_matches(password, account.password_hash):
            return
        else:
            account.password_hash = _password_hash(password)
            AdminSession.query.filter_by(admin_id=account.id).delete()
            AdminLoginAttempt.query.delete()
        db.session.commit()


_sync_admin_from_env()


def _is_loopback_admin_request():
    """Only enable the development shortcut for direct loopback clients."""
    return request.remote_addr in {'127.0.0.1', '::1'}


def _dev_admin_account():
    """Return the first admin, creating a local-only account when necessary."""
    account = AdminAccount.query.order_by(
        AdminAccount.created_at.asc(), AdminAccount.id.asc()
    ).first()
    if account is None:
        account = AdminAccount(
            username='dev-admin',
            password_hash=_password_hash(secrets.token_urlsafe(48)),
        )
        db.session.add(account)
        db.session.commit()
    return account


def _admin_from_request():
    if ADMIN_AUTH_DISABLED and _is_loopback_admin_request():
        return _dev_admin_account()
    scheme, _, token = request.headers.get('Authorization', '').partition(' ')
    if scheme.lower() != 'bearer' or not token.strip():
        return None
    token_hash = hashlib.sha256(token.strip().encode('utf-8')).hexdigest()
    session = db.session.get(AdminSession, token_hash)
    if session is None:
        return None
    expires_at = session.expires_at
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=timezone.utc)
    if expires_at <= datetime.now(timezone.utc):
        db.session.delete(session)
        db.session.commit()
        return None
    admin = db.session.get(AdminAccount, session.admin_id)
    if admin is None:
        return None
    return admin


def require_admin(function):
    @wraps(function)
    def wrapped(*args, **kwargs):
        admin = _admin_from_request()
        if admin is None:
            return _api_error('ADMIN_AUTH_REQUIRED', 'Administrator authentication required.', 401)
        g.admin_account = admin
        return function(*args, **kwargs)
    return wrapped


@app.route('/api/admin/auth-mode', methods=['GET'])
def admin_auth_mode():
    return {'auth_disabled': bool(
        ADMIN_AUTH_DISABLED and _is_loopback_admin_request()
    )}, 200


def _save_private_verification_image(upload):
    raw = upload.stream.read(MAX_VERIFICATION_IMAGE_BYTES + 1)
    if not raw:
        raise ValueError('Image is empty.')
    if len(raw) > MAX_VERIFICATION_IMAGE_BYTES:
        raise OverflowError('Each image must be 8 MB or smaller.')
    if raw.startswith(b'\xff\xd8\xff'):
        expected_format = 'JPEG'
    elif raw.startswith(b'\x89PNG\r\n\x1a\n'):
        expected_format = 'PNG'
    elif len(raw) >= 12 and raw[:4] == b'RIFF' and raw[8:12] == b'WEBP':
        expected_format = 'WEBP'
    else:
        raise ValueError('Image must be a real JPEG, PNG, or WebP file.')
    try:
        with warnings.catch_warnings():
            warnings.simplefilter('error', Image.DecompressionBombWarning)
            with Image.open(io.BytesIO(raw)) as probe:
                if probe.format != expected_format:
                    raise ValueError('Image bytes do not match the image format.')
                if (probe.width > 12_000 or probe.height > 12_000
                        or probe.width * probe.height > MAX_VERIFICATION_IMAGE_PIXELS):
                    raise ValueError('Image dimensions are too large.')
                probe.verify()
            with Image.open(io.BytesIO(raw)) as source:
                source.load()
                oriented = ImageOps.exif_transpose(source).convert('RGB')
                oriented.thumbnail((4000, 4000), Image.Resampling.LANCZOS)
                output = io.BytesIO()
                # Re-encoding strips EXIF, including GPS metadata.
                oriented.save(output, format='JPEG', quality=90, optimize=True)
    except (Image.DecompressionBombError, Image.DecompressionBombWarning,
            OSError, UnidentifiedImageError) as error:
        raise ValueError('Image is corrupt or unsupported.') from error

    key = f'{uuid.uuid4().hex}.jpg'
    _verification_storage().put(key, output.getvalue())
    return key


def _delete_verification_image(key):
    try:
        _verification_storage().delete(key)
    except Exception:
        logger.warning('Could not clean up a verification image object.')


@app.route('/api/driver/verifications', methods=['POST'])
def submit_driver_verification():
    driver_id, auth_error = _firebase_uid_from_request()
    if auth_error:
        return _api_error('AUTH_REQUIRED', 'Барои идома ҳамчун ронанда ворид шавед.', 401)
    storage_backend = os.environ.get('VERIFICATION_STORAGE_BACKEND', 'local').strip().lower()
    if (storage_backend != 's3' and
            (os.environ.get('APP_ENV', '').lower() == 'production' or os.environ.get('RENDER'))):
        return _api_error('STORAGE_NOT_CONFIGURED', 'Production verification storage is not configured.', 503)
    if storage_backend == 's3':
        try:
            _verification_storage()
        except Exception:
            return _api_error('STORAGE_NOT_CONFIGURED', 'Verification object storage is not configured.', 503)
    idempotency_key = request.form.get('idempotency_key', '').strip()
    document_type = request.form.get('document_type', '').strip().lower()
    driver_name = request.form.get('driver_name', '').strip()
    driver_phone = request.form.get('driver_phone', '').strip()
    if len(driver_name) > 128 or len(driver_phone) > 32:
        return _api_error('INVALID_DRIVER_PROFILE', 'Driver name or phone is too long.', 400)
    if not idempotency_key or len(idempotency_key) > 64:
        return _api_error('INVALID_IDEMPOTENCY_KEY', 'A valid idempotency key is required.', 400)
    if db.engine.dialect.name == 'postgresql':
        db.session.execute(
            text('SELECT pg_advisory_xact_lock(hashtext(:driver_id))'),
            {'driver_id': driver_id},
        )
    existing = DriverVerification.query.filter_by(
        driver_id=driver_id, idempotency_key=idempotency_key
    ).first()
    if existing is not None:
        return {'verification': existing.to_driver_dict(), 'duplicate': True}, 200
    cutoff = datetime.now(timezone.utc) - timedelta(minutes=10)
    VerificationSubmissionAttempt.query.filter(
        VerificationSubmissionAttempt.created_at < datetime.now(timezone.utc) - timedelta(hours=24)
    ).delete(synchronize_session=False)
    recent_count = VerificationSubmissionAttempt.query.filter(
        VerificationSubmissionAttempt.driver_id == driver_id,
        VerificationSubmissionAttempt.created_at >= cutoff,
    ).count()
    if recent_count >= 5:
        return _api_error('RATE_LIMITED', 'Too many submissions. Try again later.', 429)
    db.session.add(VerificationSubmissionAttempt(driver_id=driver_id))
    db.session.commit()
    if document_type not in {'passport', 'driving_license'}:
        return _api_error('INVALID_DOCUMENT_TYPE', 'Document type must be passport or driving_license.', 400)
    latest = _verification_status_for(driver_id)
    if latest is not None and latest.status == 'approved':
        return _api_error('ALREADY_APPROVED', 'This driver is already approved.', 409)
    if latest is not None and latest.status == 'pending':
        return _api_error('VERIFICATION_PENDING', 'A verification is already pending.', 409)
    if latest is not None and latest.status != 'rejected':
        return _api_error('INVALID_VERIFICATION_STATE', 'The current verification state does not allow resubmission.', 409)
    document = request.files.get('document_image')
    selfie = request.files.get('selfie_image')
    if document is None or selfie is None:
        return _api_error('IMAGES_REQUIRED', 'Document and selfie images are required.', 400)
    stored_keys = []
    try:
        document_key = _save_private_verification_image(document)
        stored_keys.append(document_key)
        selfie_key = _save_private_verification_image(selfie)
        stored_keys.append(selfie_key)
        verification = DriverVerification(
            driver_id=driver_id, driver_name=driver_name,
            driver_phone=driver_phone, document_type=document_type,
            document_image_key=document_key, selfie_image_key=selfie_key,
            status='pending', idempotency_key=idempotency_key,
        )
        db.session.add(verification)
        db.session.commit()
    except OverflowError as error:
        db.session.rollback()
        for key in stored_keys:
            _delete_verification_image(key)
        return _api_error('IMAGE_TOO_LARGE', str(error), 413)
    except ValueError as error:
        db.session.rollback()
        for key in stored_keys:
            _delete_verification_image(key)
        return _api_error('INVALID_IMAGE', str(error), 400)
    except IntegrityError:
        db.session.rollback()
        for key in stored_keys:
            _delete_verification_image(key)
        existing = DriverVerification.query.filter_by(
            driver_id=driver_id, idempotency_key=idempotency_key
        ).first()
        if existing is not None:
            return {'verification': existing.to_driver_dict(), 'duplicate': True}, 200
        latest = _verification_status_for(driver_id)
        if latest is not None and latest.status == 'pending':
            return _api_error('VERIFICATION_PENDING', 'A verification is already pending.', 409)
        if latest is not None and latest.status == 'approved':
            return _api_error('ALREADY_APPROVED', 'This driver is already approved.', 409)
        logger.warning('Verification submission constraint failed.')
        return _api_error('SUBMISSION_FAILED', 'Could not submit verification.', 500)
    except Exception:
        db.session.rollback()
        for key in stored_keys:
            _delete_verification_image(key)
        logger.exception('Driver verification submission failed.')
        return _api_error('SUBMISSION_FAILED', 'Could not submit verification.', 500)
    return {'verification': verification.to_driver_dict(), 'duplicate': False}, 201


@app.route('/api/driver/verification', methods=['GET'])
def get_my_driver_verification():
    driver_id, auth_error = _firebase_uid_from_request()
    if auth_error:
        return _api_error('AUTH_REQUIRED', 'Барои идома ҳамчун ронанда ворид шавед.', 401)
    verification = _verification_status_for(driver_id)
    return {'verification': verification.to_driver_dict() if verification else None}, 200


@app.route('/api/driver/notifications', methods=['GET'])
def get_my_driver_notifications():
    driver_id, auth_error = _firebase_uid_from_request()
    if auth_error:
        return _api_error('AUTH_REQUIRED', 'Барои идома ҳамчун ронанда ворид шавед.', 401)
    notifications = DriverNotification.query.filter_by(driver_id=driver_id).order_by(
        DriverNotification.created_at.desc()
    ).limit(100).all()
    return {'notifications': [item.to_dict() for item in notifications]}, 200


@app.route('/api/admin/login', methods=['POST'])
def admin_login():
    data = request.get_json(silent=True) or {}
    username = str(data.get('username', '')).strip()
    password = str(data.get('password', ''))
    if len(username) > 120 or len(password) > 1024:
        return _api_error('INVALID_CREDENTIALS', 'Invalid username or password.', 401)
    now = datetime.now(timezone.utc)
    fingerprint = hashlib.sha256(
        f"{request.remote_addr or ''}\0{username.casefold()}".encode('utf-8')
    ).hexdigest()
    if db.engine.dialect.name == 'postgresql':
        db.session.execute(
            text('SELECT pg_advisory_xact_lock(hashtext(:fingerprint))'),
            {'fingerprint': fingerprint},
        )
    AdminLoginAttempt.query.filter(
        AdminLoginAttempt.created_at < now - timedelta(days=2)
    ).delete(synchronize_session=False)
    attempt_count = AdminLoginAttempt.query.filter(
        AdminLoginAttempt.fingerprint == fingerprint,
        AdminLoginAttempt.created_at >= now - timedelta(minutes=15),
    ).count()
    if attempt_count >= 10:
        db.session.commit()
        return _api_error('RATE_LIMITED', 'Too many login attempts. Try again in 15 minutes.', 429)
    account = AdminAccount.query.filter_by(username=username).first()
    if account is None or not _password_matches(password, account.password_hash):
        db.session.add(AdminLoginAttempt(fingerprint=fingerprint, created_at=now))
        db.session.commit()
        return _api_error('INVALID_CREDENTIALS', 'Invalid username or password.', 401)
    token = secrets.token_urlsafe(32)
    token_hash = hashlib.sha256(token.encode('utf-8')).hexdigest()
    expires_at = datetime.now(timezone.utc) + timedelta(hours=ADMIN_SESSION_HOURS)
    db.session.add(AdminSession(
        token_hash=token_hash, admin_id=account.id, expires_at=expires_at,
    ))
    db.session.commit()
    return {
        'access_token': token,
        'token_type': 'Bearer',
        'expires_at': expires_at.isoformat(),
    }, 200


@app.route('/api/admin/verifications', methods=['GET'])
@require_admin
def list_admin_verifications():
    status = request.args.get('status', '').strip().lower()
    search = request.args.get('search', '').strip()
    try:
        page = max(1, int(request.args.get('page', '1')))
        per_page = min(100, max(1, int(request.args.get('per_page', '25'))))
    except ValueError:
        return _api_error('INVALID_PAGINATION', 'Page and per_page must be integers.', 400)
    query = DriverVerification.query
    if status:
        if status not in {'pending', 'approved', 'rejected'}:
            return _api_error('INVALID_STATUS', 'Unknown verification status.', 400)
        query = query.filter_by(status=status)
    if search:
        query = query.filter(DriverVerification.driver_id.ilike(f'%{search[:128]}%'))
    total = query.count()
    counts = {
        item_status: DriverVerification.query.filter_by(status=item_status).count()
        for item_status in ('pending', 'approved', 'rejected')
    }
    items = query.order_by(DriverVerification.created_at.desc()).offset(
        (page - 1) * per_page
    ).limit(per_page).all()
    return {
        'items': [{
            **item.to_admin_dict(),
            'document_image_url': f'/api/admin/verifications/{item.id}/images/document',
            'selfie_image_url': f'/api/admin/verifications/{item.id}/images/selfie',
        } for item in items],
        'page': page, 'per_page': per_page, 'total': total,
        'pages': (total + per_page - 1) // per_page,
        'counts': counts,
    }, 200


@app.route('/api/admin/verifications/<verification_id>', methods=['GET'])
@require_admin
def get_admin_verification(verification_id):
    verification = db.session.get(DriverVerification, verification_id)
    if verification is None:
        return _api_error('NOT_FOUND', 'Verification not found.', 404)
    return {
        'verification': {
            **verification.to_admin_dict(),
            'document_image_url': f'/api/admin/verifications/{verification.id}/images/document',
            'selfie_image_url': f'/api/admin/verifications/{verification.id}/images/selfie',
        }
    }, 200


@app.route('/api/admin/verifications/<verification_id>/images/<kind>', methods=['GET'])
@require_admin
def get_admin_verification_image(verification_id, kind):
    verification = db.session.get(DriverVerification, verification_id)
    if verification is None:
        return _api_error('NOT_FOUND', 'Verification not found.', 404)
    keys = {'document': verification.document_image_key, 'selfie': verification.selfie_image_key}
    key = keys.get(kind)
    if key is None or os.path.basename(key) != key:
        return _api_error('NOT_FOUND', 'Image not found.', 404)
    if not key:
        return _api_error('NOT_FOUND', 'Image not found.', 404)
    try:
        image = _verification_storage().get(key)
    except FileNotFoundError:
        return _api_error('NOT_FOUND', 'Image not found.', 404)
    except Exception:
        logger.warning('Could not read a private verification image.')
        return _api_error('STORAGE_UNAVAILABLE', 'Image storage is unavailable.', 503)
    response = send_file(io.BytesIO(image), mimetype='image/jpeg', conditional=False, max_age=0)
    response.headers['Cache-Control'] = 'no-store, private'
    response.headers['X-Content-Type-Options'] = 'nosniff'
    return response


def _review_verification(verification_id, decision, reason=''):
    verification = db.session.get(DriverVerification, verification_id)
    if verification is None:
        return _api_error('NOT_FOUND', 'Verification not found.', 404)
    if verification.status != 'pending':
        return _api_error('ALREADY_REVIEWED', 'Verification has already been reviewed.', 409)
    if decision == 'rejected' and not 3 <= len(reason) <= 500:
        return _api_error('INVALID_REASON', 'Rejection reason must contain 3 to 500 characters.', 400)
    admin = g.admin_account
    now = datetime.now(timezone.utc)
    result = db.session.execute(
        update(DriverVerification)
        .where(DriverVerification.id == verification_id, DriverVerification.status == 'pending')
        .values(
            status=decision,
            reject_reason=reason if decision == 'rejected' else None,
            reviewed_by=admin.id,
            reviewed_at=now,
            updated_at=now,
        )
    )
    if result.rowcount != 1:
        db.session.rollback()
        return _api_error('ALREADY_REVIEWED', 'Verification has already been reviewed.', 409)
    message = (
        'Шумо аз санҷиш гузаштед, метавонед барномаро истифода баред'
        if decision == 'approved' else reason
    )
    db.session.add(VerificationAuditLog(
        verification_id=verification_id, actor_admin_id=admin.id,
        action=decision, reason=reason if decision == 'rejected' else None,
    ))
    notification_title = 'Табрик!' if decision == 'approved' else 'Дархост рад шуд'
    notification_body = (
        'Дархости шумо қабул шуд. Акнун метавонед ҳамчун ронанда кор кунед.'
        if decision == 'approved' else
        'Дархости шумо қабул нашуд. Лутфан ҳуҷҷатҳоро аз нав равон кунед.'
    )
    safe_reason = _tajik_notification_reason(reason)
    if decision == 'rejected' and safe_reason:
        notification_body = f'{notification_body}\n{safe_reason}'
    message = notification_body
    db.session.add(DriverNotification(
        driver_id=verification.driver_id, verification_id=verification_id,
        message=message,
    ))
    try:
        db.session.commit()
    except Exception:
        db.session.rollback()
        logger.warning('Verification review transaction failed.')
        return _api_error('REVIEW_FAILED', 'Could not save verification review.', 500)
    db.session.refresh(verification)
    send_push(
        verification.driver_id, notification_title, notification_body,
        data={'type': 'driver_verification', 'status': decision},
    )
    return {'verification': verification.to_admin_dict()}, 200


@app.route('/api/admin/verifications/<verification_id>/approve', methods=['POST'])
@require_admin
def approve_admin_verification(verification_id):
    return _review_verification(verification_id, 'approved')


@app.route('/api/admin/verifications/<verification_id>/reject', methods=['POST'])
@require_admin
def reject_admin_verification(verification_id):
    data = request.get_json(silent=True) or {}
    reason = str(data.get('reason', '')).strip()
    return _review_verification(verification_id, 'rejected', reason)


def _delete_favorites(uid):
    """Forget favourites kept by or about a user. The caller commits."""
    FavoriteDriver.query.filter(
        (FavoriteDriver.passenger_uid == uid) | (FavoriteDriver.driver_uid == uid)
    ).delete()


def _delete_user_records(uid, actor_id):
    """Delete what is kept about a user as a driver, and their profile.

    The caller commits. Returns the verification images and the avatar files
    that are left to remove.
    """
    image_keys = []
    for verification in DriverVerification.query.filter_by(driver_id=uid).all():
        image_keys += [verification.document_image_key, verification.selfie_image_key]
        db.session.add(VerificationAuditLog(
            verification_id=verification.id, actor_admin_id=actor_id,
            action='deleted',
        ))
        db.session.delete(verification)
    for model in (DriverNotification, VerificationSubmissionAttempt, Review):
        model.query.filter_by(driver_id=uid).delete()
    Earning.query.filter_by(owner_uid=uid).delete()
    DriverStat.query.filter_by(uid=uid).delete()
    UserReport.query.filter(
        (UserReport.reporter_uid == uid) | (UserReport.reported_uid == uid)
    ).delete()
    UserBlock.query.filter(
        (UserBlock.blocker_uid == uid) | (UserBlock.blocked_uid == uid)
    ).delete()
    _delete_favorites(uid)
    avatar_names = [
        name for (name,) in db.session.query(AvatarImage.filename).filter_by(uid=uid)
    ]
    AvatarImage.query.filter_by(uid=uid).delete()
    UserProfile.query.filter_by(uid=uid).delete()
    return image_keys, avatar_names


def _remove_upload(folder, name):
    try:
        os.remove(os.path.join(UPLOAD_ROOT, folder, name))
    except OSError:
        pass


@app.route('/api/admin/drivers/<driver_id>', methods=['DELETE'])
@require_admin
def delete_admin_driver(driver_id):
    """Remove everything kept about a driver.

    The next time the driver opens the app they are unverified, so they must
    send the document and the selfie again. The audit log is kept.
    """
    if DriverVerification.query.filter_by(driver_id=driver_id).first() is None:
        return _api_error('NOT_FOUND', 'Driver not found.', 404)

    # Before the profile, which holds the address for notifications, is gone.
    send_push(
        driver_id, 'Маълумоти ронанда нест шуд',
        'Барои идома ҳуҷҷатҳоро аз нав равон кунед.',
        data={'type': 'driver_verification', 'status': 'deleted'},
    )
    for trip in Trip.query.filter_by(owner_uid=driver_id).all():
        _delete_trip(trip)

    image_keys, avatar_names = _delete_user_records(driver_id, g.admin_account.id)
    db.session.commit()

    # Files go last: if the database fails, the driver stays complete.
    for key in image_keys:
        _delete_verification_image(key)
    for name in avatar_names:
        _remove_upload('avatars', name)
    return {'ok': True}, 200


def _last_nine_digits(phone):
    return ''.join(filter(str.isdigit, str(phone or '')))[-9:]


def _delete_passenger_bookings(uid):
    """Remove a passenger's bookings and give back seats of trips to come.

    The caller commits. Returns the trips that got seats back.
    """
    freed_trips = {}
    for booking in Booking.query.filter_by(passenger_uid=uid).all():
        Review.query.filter_by(booking_id=booking.id).delete()
        trip = Trip.query.filter_by(id=booking.trip_id).with_for_update().first()
        if (booking.status == 'approved' and booking.kind != 'parcel'
                and trip is not None and trip.status in {'active', 'booked'}):
            if trip.started_at is not None:
                # The passenger is on the way: the driver's earnings still
                # need the seats, but not who sits there.
                booking.passenger_uid = None
                booking.passenger_name = ''
                booking.passenger_phone = ''
                continue
            trip.available_seats += booking.requested_seats
            trip.status = 'active'
            freed_trips[trip.id] = trip
        db.session.delete(booking)

    # Bookings from before accounts were stored carry only a phone number.
    profile = db.session.get(UserProfile, uid)
    phone = _last_nine_digits(profile.phone if profile else '')
    if len(phone) == 9:
        for booking in Booking.query.filter(
                Booking.passenger_uid.is_(None), Booking.passenger_phone != ''):
            if _last_nine_digits(booking.passenger_phone) == phone:
                booking.passenger_name = ''
                booking.passenger_phone = ''
    return list(freed_trips.values())


def _delete_unused_car_images():
    """Delete car photos that no trip shows any more. The caller commits."""
    columns = (
        Trip.car_photo_front, Trip.car_photo_rear, Trip.car_photo_side,
        Trip.car_thumb_front, Trip.car_thumb_rear, Trip.car_thumb_side,
    )
    used = {
        path.rsplit('/', 1)[-1]
        for row in db.session.query(*columns).all() for path in row if path
    }
    unused = [
        name for (name,) in db.session.query(CarImage.filename) if name not in used
    ]
    for name in unused:
        CarImage.query.filter_by(filename=name).delete()
    return unused


@app.route('/api/users/<user_id>', methods=['DELETE'])
def delete_own_account(user_id):
    """Delete the caller's account and everything kept about them.

    It is safe to call again after a failure. The admin audit log keeps the
    decision on a verification, without a name, phone or picture.
    """
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    if owner_uid != user_id:
        return {'ok': False, 'error': 'Иҷозат нест'}, 403

    # The documents go first: once their records are gone nobody could find
    # them again.
    try:
        for verification in DriverVerification.query.filter_by(driver_id=user_id).all():
            for key in (verification.document_image_key, verification.selfie_image_key):
                _verification_storage().delete(key)
    except Exception as error:
        logger.error(
            'Account deletion stopped: verification storage failed (error type: %s).',
            type(error).__name__,
        )
        return {'ok': False, 'error': 'Ҳисоб нест нашуд. Баъдтар аз нав кӯшиш кунед.'}, 503

    for trip in Trip.query.filter_by(owner_uid=user_id).all():
        trip_id = trip.id
        _delete_trip(trip)
        # Photos saved by older server versions.
        folder = trip_id.replace('/', '_').replace('\\', '_')
        shutil.rmtree(os.path.join(UPLOAD_ROOT, f'trip_{folder}'), ignore_errors=True)
    Booking.query.filter_by(driver_id=user_id).update(
        {'driver_id': '', 'driver_message': ''}
    )
    freed_trips = _delete_passenger_bookings(user_id)
    RouteAlert.query.filter_by(passenger_uid=user_id).delete()
    _, avatar_names = _delete_user_records(user_id, 'account-owner')
    car_names = _delete_unused_car_images()
    db.session.commit()

    for name in avatar_names:
        _remove_upload('avatars', name)
    for name in car_names:
        _remove_upload('cars', name)
    for trip in freed_trips:
        socketio.emit('trip_updated', trip.to_dict())
        send_push(
            trip.owner_uid, 'Мусофир сафарро бекор кард',
            'Ҷойи ӯ дар сафари шумо холӣ шуд.',
            {'type': 'alert', 'event': 'booking_cancelled'},
        )
    logger.info('An account was deleted by its owner.')
    return {'ok': True, 'firebase_user_deleted': _delete_firebase_user(user_id)}, 200


@app.route('/delete-account', methods=['GET'])
def delete_account_page():
    """The public page Google Play links to for account deletion."""
    project_id = os.environ.get('FIREBASE_PROJECT_ID', 'intertaxi-5b711')
    api_key = os.environ.get('FIREBASE_WEB_API_KEY', '').strip()
    return render_template(
        'delete_account.html',
        firebase_config={
            'apiKey': api_key,
            'authDomain': f'{project_id}.firebaseapp.com',
            'projectId': project_id,
        } if api_key else None,
        support_email=os.environ.get('SUPPORT_EMAIL', '').strip(),
    )


@app.route('/privacy', methods=['GET'])
def privacy_page():
    """The public privacy policy. Update it when the app collects new data."""
    return render_template(
        'privacy.html',
        developer_name=os.environ.get('DEVELOPER_NAME', '').strip(),
        support_email=os.environ.get('SUPPORT_EMAIL', '').strip(),
    )


# ---------------------------------------------------------------------------
# REST endpoints
# ---------------------------------------------------------------------------
@app.route('/')
def index():
    """Show all trips in a simple HTML page for debugging."""
    trips = Trip.query.order_by(Trip.created_at.desc()).all()
    html = '''
    <!DOCTYPE html>
    <html>
    <head>
        <title>InterTaxi - Trips</title>
        <meta http-equiv="refresh" content="5">
        <style>
            body { font-family: Arial; margin: 20px; background: #f5f5f5; }
            h1 { color: #0066FF; }
            .trip { background: white; padding: 15px; margin: 10px 0; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
            .route { font-size: 18px; font-weight: bold; }
            .details { color: #666; margin-top: 5px; }
            .status { display: inline-block; padding: 3px 8px; border-radius: 4px; font-size: 12px; font-weight: bold; }
            .active { background: #4CAF50; color: white; }
            .booked { background: #999; color: white; }
            .empty { text-align: center; padding: 40px; color: #999; }
            .stats { background: #0066FF; color: white; padding: 10px 15px; border-radius: 8px; margin-bottom: 20px; }
        </style>
    </head>
    <body>
        <h1>🚗 InterTaxi - Live Trips</h1>
        <div class="stats">
            Total trips: ''' + str(len(trips)) + ''' | Auto-refresh: 5s
        </div>
        <a href="/api/trips" style="color:#0066FF;">View JSON API</a>
        <hr>
    '''
    if not trips:
        html += '<div class="empty"><h2>No trips posted yet</h2><p>Post a trip from the Flutter app and refresh this page</p></div>'
    else:
        for t in trips:
            html += f'''
            <div class="trip">
                <span class="status {'active' if t.status == 'active' else 'booked'}">{t.status.upper()}</span>
                <div class="route">📍 {t.from_location} → {t.to_location}</div>
                <div class="details">
                    💰 Price: {t.price} Somoni &nbsp;|&nbsp; 🪑 Seats: {t.available_seats}<br>
                    🕐 Departure: {t.departure_time}<br>
                    👤 Driver: {t.driver_name or 'N/A'}
                </div>
            </div>
            '''
    html += '</body></html>'
    return render_template_string(html)


def _parcel_price(value):
    try:
        return min(max(int(value or 0), 0), 100000)
    except (TypeError, ValueError):
        return 0


MAX_TRIP_STOPS = 10


def _read_stops(data):
    """The checked towns on the way as JSON text, or None when they are wrong."""
    stops = data.get('stops') or []
    if not isinstance(stops, list) or len(stops) > MAX_TRIP_STOPS:
        return None
    places = [data['from_location'], data['to_location']]
    checked, last_share = [], 0
    for stop in stops:
        if not isinstance(stop, dict):
            return None
        name, share = stop.get('name'), stop.get('share')
        name = name.strip() if isinstance(name, str) else ''
        if not name or len(name) > 256 or type(share) is not int:
            return None
        if not last_share < share < 1000:
            return None
        if any(same_place(name, place) for place in places):
            return None
        places.append(name)
        checked.append({'name': name, 'share': share})
        last_share = share
    return json.dumps(checked, ensure_ascii=False) if checked else ''


def _create_trip(data, fallback_driver_id='rest', owner_uid=None):
    """Validate payload and persist a new trip announcement.

    Shared by the Socket.IO ``post_trip`` handler and the REST
    ``POST /api/trips`` endpoint so both paths behave identically.

    Returns a ``(trip_or_None, error_or_None)`` tuple.
    """
    if not isinstance(data, dict):
        return None, 'Маълумоти дархост нодуруст аст'
    if not owner_uid or not _driver_is_approved(owner_uid):
        return None, 'Пеш аз оғози кор тасдиқи ронанда лозим аст'

    required = ['from_location', 'to_location', 'departure_time', 'price', 'available_seats']
    missing = [f for f in required if f not in data or not str(data[f]).strip()]
    if missing:
        return None, f'Missing required fields: {", ".join(missing)}'

    try:
        price = int(data['price'])
        seats = int(data['available_seats'])
        if price <= 0 or seats <= 0:
            raise ValueError
    except (ValueError, TypeError):
        return None, 'Price and available_seats must be positive integers'

    try:
        duration_minutes = max(int(data.get('duration_minutes') or 0), 0)
    except (ValueError, TypeError):
        duration_minutes = 0

    stops = _read_stops(data)
    if stops is None:
        return None, 'Шаҳрҳои сари роҳ нодурустанд'

    trip = Trip(
        driver_id=owner_uid,
        owner_uid=owner_uid,
        driver_name=str(data.get('driver_name') or '').strip(),
        driver_phone=str(data.get('driver_phone') or '').strip(),
        from_location=str(data['from_location']).strip(),
        to_location=str(data['to_location']).strip(),
        departure_time=str(data['departure_time']),
        duration_minutes=duration_minutes,
        car_brand=str(data.get('car_brand') or '').strip() or None,
        car_model=str(data.get('car_model') or '').strip() or None,
        car_color=str(data.get('car_color') or '').strip() or None,
        car_plate=str(data.get('car_plate') or '').strip() or None,
        women_families=data.get('women_families') is True,
        parcel_price=_parcel_price(data.get('parcel_price')),
        stops=stops,
        price=price,
        available_seats=seats,
        status='active',
    )
    db.session.add(trip)
    db.session.commit()
    alerted = _notify_route_alerts(trip)
    _notify_followers(trip, skip=alerted)
    return trip, None


ROUTE_ALERT_LIFETIME = timedelta(days=30)
MAX_ROUTE_ALERTS = 10


def _route_key(from_location, to_location):
    # Compared in Python: SQLite cannot lower-case Cyrillic letters.
    return (
        ' '.join(str(from_location).split()).casefold(),
        ' '.join(str(to_location).split()).casefold(),
    )


def _notify_route_alerts(trip):
    """Tell the waiting passengers about a new trip, once each."""
    if _has_departed(trip):
        return []
    RouteAlert.query.filter(
        RouteAlert.created_at < datetime.utcnow() - ROUTE_ALERT_LIFETIME
    ).delete()
    waiting = []
    for alert in RouteAlert.query.all():
        part = trip_part(trip, alert.from_location, alert.to_location)
        if part and alert.passenger_uid != trip.owner_uid:
            waiting.append((alert.passenger_uid, part))
            db.session.delete(alert)
    db.session.commit()
    for uid, part in waiting:
        send_push(
            uid,
            'Мошин пайдо шуд',
            f"{part['from_location']} → {part['to_location']}: {part['price']} сомонӣ",
            {'type': 'alert', 'event': 'route_alert', 'trip_id': trip.id},
        )
    return [uid for uid, _ in waiting]


def _notify_followers(trip, skip):
    """Tell passengers who keep this driver about the new trip."""
    if _has_departed(trip) or not trip.owner_uid:
        return
    for favorite in FavoriteDriver.query.filter_by(driver_uid=trip.owner_uid).all():
        if favorite.passenger_uid in skip:
            continue
        send_push(
            favorite.passenger_uid,
            'Ронандаи дӯстдошта эълон гузошт',
            f'{trip.from_location} → {trip.to_location}: {trip.price} сомонӣ',
            {'type': 'alert', 'event': 'route_alert', 'trip_id': trip.id},
        )


def _favorite_driver_dict(favorite):
    trips = Trip.query.filter_by(owner_uid=favorite.driver_uid).order_by(
        Trip.created_at.desc()
    ).all()
    profile = db.session.get(UserProfile, favorite.driver_uid)
    name = next((trip.driver_name for trip in trips if trip.driver_name), '')
    if not name and profile:
        name = f'{profile.first_name or ""} {profile.last_name or ""}'.strip()
    rating, rating_count = driver_rating(favorite.driver_uid)
    return {
        'id': favorite.id,
        'name': name,
        'avatar_url': profile.to_dict()['avatar_url'] if profile else None,
        'rating': rating,
        'rating_count': rating_count,
        # The same public rides anyone sees, without the phone.
        'trips': [
            trip.to_dict() for trip in trips
            if trip.status == 'active' and not _has_departed(trip)
        ],
    }


@app.route('/api/favorite-drivers', methods=['GET'])
def get_favorite_drivers():
    """The caller's favourites, or with trip_id whether its driver is one."""
    passenger_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    mine = FavoriteDriver.query.filter_by(passenger_uid=passenger_uid)
    trip_id = request.args.get('trip_id', '').strip()
    if trip_id:
        trip = db.session.get(Trip, trip_id)
        favorite = mine.filter_by(driver_uid=trip.owner_uid).first() if trip else None
        return {'favorite_id': favorite.id if favorite else None}, 200
    return {'drivers': [
        _favorite_driver_dict(favorite)
        for favorite in mine.order_by(FavoriteDriver.created_at.desc())
    ]}, 200


@app.route('/api/favorite-drivers', methods=['POST'])
def add_favorite_driver():
    """Keep the driver of a trip. The driver's account id is never sent out."""
    passenger_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    trip_id = str((request.get_json(silent=True) or {}).get('trip_id') or '')
    trip = db.session.get(Trip, trip_id)
    if trip is None or not trip.owner_uid:
        return {'ok': False, 'error': 'Сафар ёфт нашуд'}, 404
    if trip.owner_uid == passenger_uid:
        return {'ok': False, 'error': 'Иҷозат нест'}, 409
    keys = {'passenger_uid': passenger_uid, 'driver_uid': trip.owner_uid}
    favorite = FavoriteDriver.query.filter_by(**keys).first()
    if favorite is None:
        favorite = FavoriteDriver(**keys)
        db.session.add(favorite)
        try:
            db.session.commit()
        except IntegrityError:
            db.session.rollback()
            favorite = FavoriteDriver.query.filter_by(**keys).first()
    return {'ok': True, 'id': favorite.id}, 200


@app.route('/api/favorite-drivers/<favorite_id>', methods=['DELETE'])
def remove_favorite_driver(favorite_id):
    passenger_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    FavoriteDriver.query.filter_by(
        id=favorite_id, passenger_uid=passenger_uid
    ).delete()
    db.session.commit()
    return {'ok': True}, 200


@app.route('/api/route-demand', methods=['GET'])
def route_demand():
    """How many passengers wait on each route, for approved drivers only."""
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error
    routes, waiting = {}, {}
    for alert in RouteAlert.query.filter(
        RouteAlert.created_at >= datetime.utcnow() - ROUTE_ALERT_LIFETIME
    ).order_by(RouteAlert.created_at.asc()):
        if alert.passenger_uid == owner_uid:
            continue
        key = _route_key(alert.from_location, alert.to_location)
        routes.setdefault(key, (alert.from_location, alert.to_location))
        waiting.setdefault(key, set()).add(alert.passenger_uid)
    busiest = sorted(waiting, key=lambda key: -len(waiting[key]))[:5]
    return {'routes': [{
        'from_location': routes[key][0],
        'to_location': routes[key][1],
        'count': len(waiting[key]),
    } for key in busiest]}, 200


@app.route('/api/route-alerts', methods=['POST'])
def create_route_alert():
    """Remember that the caller waits for a trip on this route."""
    passenger_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    data = request.get_json(silent=True)
    data = data if isinstance(data, dict) else {}
    from_location = str(data.get('from_location') or '').strip()[:256]
    to_location = str(data.get('to_location') or '').strip()[:256]
    if not from_location or not to_location:
        return {'ok': False, 'error': 'Лутфан ҷойи оғоз ва таъинро интихоб кунед'}, 400

    alerts = RouteAlert.query.filter_by(passenger_uid=passenger_uid).filter(
        RouteAlert.created_at >= datetime.utcnow() - ROUTE_ALERT_LIFETIME
    ).all()
    route = _route_key(from_location, to_location)
    if any(_route_key(a.from_location, a.to_location) == route for a in alerts):
        return {'ok': True}, 201
    if len(alerts) >= MAX_ROUTE_ALERTS:
        return {'ok': False, 'error': 'Шумо аллакай 10 масирро интизоред'}, 409
    db.session.add(RouteAlert(
        passenger_uid=passenger_uid,
        from_location=from_location,
        to_location=to_location,
    ))
    db.session.commit()
    return {'ok': True}, 201


TAJIKISTAN_TIME = timezone(timedelta(hours=5))


def _has_departed(trip):
    """Whether the trip has already left. The app sends Tajikistan time."""
    try:
        departure = datetime.fromisoformat(str(trip.departure_time).strip())
    except ValueError:
        return False
    if departure.tzinfo is None:
        departure = departure.replace(tzinfo=TAJIKISTAN_TIME)
    return departure < datetime.now(timezone.utc)


@app.route('/api/trips', methods=['GET'])
def get_trips_rest():
    """Return all active trips as JSON.

    With a route this is a passenger's search, so trips that have left are
    not returned. The full list keeps them: the driver app looks up its own
    running trip there.
    """
    expire_stale_bookings()
    trips = Trip.query.filter_by(status='active').order_by(Trip.created_at.desc()).all()
    if request.args.get('from', '').strip() or request.args.get('to', '').strip():
        trips = [trip for trip in trips if not _has_departed(trip)]
    uid = _optional_uid_from_request()
    return {'trips': [
        t.to_dict(include_phone=bool(uid) and t.owner_uid == uid) for t in trips
    ]}, 200


def _optional_uid_from_request():
    """The signed-in caller of a public address, or None for anyone else."""
    scheme, _, token = request.headers.get('Authorization', '').partition(' ')
    if scheme.lower() != 'bearer' or not token.strip():
        return None
    try:
        return _firebase_uid_for_token(token.strip())
    except Exception:
        return None


@app.route('/api/trips', methods=['POST'])
def create_trip_rest():
    """Create a trip announcement via a plain HTTP POST (JSON body).

    This is the REST fallback used by the Flutter app so driver
    announcements reach the backend (and the web UI at ``/``) even when
    no Socket.IO connection is active.
    """
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error

    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error

    data = request.get_json(silent=True) or {}
    trip, error = _create_trip(data, owner_uid=owner_uid)
    if error:
        return {'error': error}, 400
    logger.info('Driver trip posted.')
    # Notify connected passengers in real time as well.
    socketio.emit('new_trip', trip.to_dict())
    return {'trip': trip.to_dict(include_phone=True)}, 201


@app.route('/api/trips/<trip_id>/photos', methods=['POST'])
def upload_trip_photos(trip_id):
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error
    trip = db.session.get(Trip, trip_id)
    if trip is None:
        return {'ok': False, 'error': 'Сафар ёфт нашуд'}, 404
    if trip.owner_uid != owner_uid:
        return {'ok': False, 'error': 'Иҷозат нест'}, 403

    labels = ('front', 'rear', 'side')
    uploads = {label: request.files.get(label) for label in labels}
    if any(upload is None for upload in uploads.values()):
        return {'ok': False, 'error': 'Ҳар се акс лозим аст'}, 400

    safe_trip_id = trip.id.replace('/', '_').replace('\\', '_')
    # Photos saved by older server versions.
    trip_directory = os.path.join(UPLOAD_ROOT, f'trip_{safe_trip_id}')
    os.makedirs(UPLOAD_ROOT, exist_ok=True)
    staging_directory = tempfile.mkdtemp(
        prefix=f'.trip_{safe_trip_id}_', dir=UPLOAD_ROOT
    )
    timestamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    generated_paths = {}
    try:
        for label, upload in uploads.items():
            image_bytes = upload.stream.read(MAX_TRIP_PHOTO_BYTES + 1)
            if len(image_bytes) > MAX_TRIP_PHOTO_BYTES:
                return {'ok': False, 'error': 'Ҳар акс бояд на зиёда аз 8 МБ бошад'}, 413
            try:
                with warnings.catch_warnings():
                    warnings.simplefilter('error', Image.DecompressionBombWarning)
                    image = Image.open(io.BytesIO(image_bytes))
                    if image.format not in {'JPEG', 'PNG', 'WEBP'}:
                        return {'ok': False, 'error': 'Аксҳо бояд JPG, PNG ё WebP бошанд'}, 400
                    image.load()
                    image = ImageOps.exif_transpose(image).convert('RGB')
                image.thumbnail((1280, 1280), Image.Resampling.LANCZOS)
                full_name = f'{label}_{timestamp}.webp'
                thumb_name = f'{label}_{timestamp}_thumb.webp'
                image.save(
                    os.path.join(staging_directory, full_name),
                    format='WEBP', quality=80, method=6,
                )
                thumbnail = image.copy()
                thumbnail.thumbnail((360, 360), Image.Resampling.LANCZOS)
                thumbnail.save(
                    os.path.join(staging_directory, thumb_name),
                    format='WEBP', quality=70, method=6,
                )
                generated_paths[label] = (
                    f'/uploads/trip_{safe_trip_id}/{full_name}',
                    f'/uploads/trip_{safe_trip_id}/{thumb_name}',
                )
            except (
                Image.DecompressionBombError,
                Image.DecompressionBombWarning,
                OSError,
                UnidentifiedImageError,
                ValueError,
            ):
                return {'ok': False, 'error': 'Яке аз аксҳо дуруст нест'}, 400

        # The disk is emptied on every restart: keep a copy in the database
        # and name it after its content.
        for label, paths in generated_paths.items():
            stored_paths = []
            for path in paths:
                saved_name = path.rsplit('/', 1)[1]
                with open(os.path.join(staging_directory, saved_name), 'rb') as saved:
                    picture = saved.read()
                name = f'{hashlib.sha256(picture).hexdigest()}.webp'
                if db.session.get(CarImage, name) is None:
                    db.session.add(CarImage(filename=name, data=picture))
                    db.session.flush()
                os.replace(
                    os.path.join(staging_directory, saved_name),
                    os.path.join(staging_directory, name),
                )
                stored_paths.append(f'/uploads/cars/{name}')
            generated_paths[label] = tuple(stored_paths)

        cars_directory = os.path.join(UPLOAD_ROOT, 'cars')
        os.makedirs(cars_directory, exist_ok=True)
        for name in os.listdir(staging_directory):
            os.replace(
                os.path.join(staging_directory, name),
                os.path.join(cars_directory, name),
            )
        shutil.rmtree(trip_directory, ignore_errors=True)
        trip.car_photo_front, trip.car_thumb_front = generated_paths['front']
        trip.car_photo_rear, trip.car_thumb_rear = generated_paths['rear']
        trip.car_photo_side, trip.car_thumb_side = generated_paths['side']
        db.session.commit()
        updated_trip = trip.to_dict()
        socketio.emit('trip_updated', updated_trip)
        return {'ok': True, 'trip': trip.to_dict(include_phone=True)}, 200
    except Exception:
        db.session.rollback()
        app.logger.exception('Trip photo upload failed for trip %s', trip_id)
        return {'ok': False, 'error': 'Боргузории акс иҷро нашуд'}, 500
    finally:
        if os.path.isdir(staging_directory):
            shutil.rmtree(staging_directory, ignore_errors=True)


@app.route('/api/users/<user_id>', methods=['GET', 'PUT'])
def get_user_profile(user_id):
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    if owner_uid != user_id:
        return {'ok': False, 'error': 'Иҷозат нест'}, 403
    profile = db.session.get(UserProfile, user_id)
    if request.method == 'PUT':
        data = request.get_json(silent=True) or {}
        profile = profile or UserProfile(uid=user_id)
        for field in ('first_name', 'last_name', 'phone', 'birth_year', 'gender', 'role', 'registration_step'):
            if field in data:
                setattr(profile, field, str(data[field]).strip()[:128])
        db.session.add(profile)
        db.session.commit()
    return {'user': profile.to_dict() if profile else {'uid': user_id, 'avatar_url': None}}, 200


@app.route('/api/users/<user_id>/avatar', methods=['POST'])
def upload_user_avatar(user_id):
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    if owner_uid != user_id:
        return {'ok': False, 'error': 'Иҷозат нест'}, 403
    uploaded = request.files.get('file')
    if uploaded is None:
        return {'ok': False, 'error': 'Акс лозим аст'}, 400
    try:
        image = Image.open(uploaded.stream)
        image = ImageOps.exif_transpose(image).convert('RGB')
        image.thumbnail((512, 512), Image.Resampling.LANCZOS)
        directory = os.path.join(UPLOAD_ROOT, 'avatars')
        os.makedirs(directory, exist_ok=True)
        filename = f'{user_id}_{int(datetime.now(timezone.utc).timestamp() * 1000)}.webp'
        path = os.path.join(directory, filename)
        image.save(path, 'WEBP', quality=80)
        with open(path, 'rb') as saved:
            picture = saved.read()
    except (Image.DecompressionBombError, OSError, UnidentifiedImageError, ValueError):
        return {'ok': False, 'error': 'Акс нодуруст аст'}, 400
    avatar_url = f'/uploads/avatars/{filename}'
    profile = db.session.get(UserProfile, user_id) or UserProfile(uid=user_id)
    profile.avatar_url = avatar_url
    db.session.add(profile)
    AvatarImage.query.filter_by(uid=user_id).delete()
    db.session.add(AvatarImage(filename=filename, uid=user_id, data=picture))
    db.session.commit()
    return {'ok': True, 'avatar_url': f'{request.url_root.rstrip("/")}{avatar_url}'}, 200


@app.route('/api/users/<user_id>/push-token', methods=['POST'])
def save_push_token(user_id):
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    if owner_uid != user_id:
        return {'ok': False, 'error': 'Иҷозат нест'}, 403
    token = str((request.get_json(silent=True) or {}).get('token', '')).strip()
    if not token:
        return {'ok': False, 'error': 'Нишонаи огоҳинома лозим аст'}, 400
    profile = db.session.get(UserProfile, user_id) or UserProfile(uid=user_id)
    UserProfile.query.filter(
        UserProfile.push_token == token, UserProfile.uid != user_id
    ).update({'push_token': ''})
    profile.push_token = token
    db.session.add(profile)
    db.session.commit()
    return {'ok': True}, 200


@app.route('/uploads/<path:filename>', methods=['GET'])
def uploaded_trip_photo(filename):
    folder, _, name = filename.partition('/')
    stored = {'avatars': AvatarImage, 'cars': CarImage}.get(folder)
    if stored is not None and not os.path.isfile(os.path.join(UPLOAD_ROOT, folder, name)):
        picture = db.session.get(stored, name)
        if picture is not None:
            return Response(
                picture.data,
                mimetype='image/webp',
                headers={'Cache-Control': 'public, max-age=31536000, immutable'},
            )
    response = send_from_directory(
        UPLOAD_ROOT,
        filename,
        mimetype='image/webp',
        max_age=31536000,
        conditional=True,
    )
    response.headers['Cache-Control'] = 'public, max-age=31536000, immutable'
    return response


@app.route('/api/trips/<trip_id>/start', methods=['POST'])
def start_trip_rest(trip_id):
    """Start an owned trip after verifying the Firebase bearer token."""
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error

    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error

    trip = db.session.get(Trip, trip_id)
    if trip is None:
        return {'ok': False, 'error': 'Сафар ёфт нашуд'}, 404
    if trip.owner_uid != owner_uid:
        logger.warning('Rejected trip start by a non-owner.')
        return {'ok': False, 'error': 'Иҷозат нест'}, 403
    if trip.status not in {'active', 'booked'}:
        return {'ok': False, 'error': 'Ин сафарро оғоз кардан мумкин нест'}, 409
    if trip.started_at is None:
        trip.started_at = datetime.utcnow()
        db.session.commit()
    return {
        'ok': True,
        'trip_id': trip.id,
        'started_at': trip.started_at.isoformat() + 'Z',
    }, 200


@app.route('/api/trips/<trip_id>/departure', methods=['POST'])
def change_departure_rest(trip_id):
    """The driver moves the departure time; waiting passengers are told."""
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error
    value = (request.get_json(silent=True) or {}).get('departure_time')
    value = value.strip()[:64] if isinstance(value, str) else ''
    try:
        departure = datetime.fromisoformat(value)
    except ValueError:
        return {'ok': False, 'error': 'Вақти рафтан нодуруст аст'}, 400
    moment = departure if departure.tzinfo else departure.replace(tzinfo=TAJIKISTAN_TIME)
    now = datetime.now(timezone.utc)
    if moment <= now:
        return {'ok': False, 'error': 'Вақти рафтан бояд дар оянда бошад'}, 400

    trip = Trip.query.filter_by(id=trip_id).with_for_update().first()
    if trip is None:
        return {'ok': False, 'error': 'Сафар ёфт нашуд'}, 404
    if trip.owner_uid != owner_uid:
        return {'ok': False, 'error': 'Иҷозат нест'}, 403
    if trip.started_at is not None or trip.status not in {'active', 'booked'}:
        return {'ok': False, 'error': 'Вақти ин сафарро тағйир додан мумкин нест'}, 409
    if value == trip.departure_time:
        return {'ok': True, 'trip': trip.to_dict(include_phone=True)}, 200

    trip.departure_time = value
    waiting = Booking.query.filter(
        Booking.trip_id == trip.id,
        Booking.status.in_(('pending', 'approved')),
    ).all()
    for booking in waiting:
        # Someone who gets in on the way is told the time at that place.
        leaves = datetime.fromisoformat(pickup_time(trip, booking.from_location))
        booking.decision_message = (
            f"Вақти рафтан тағйир ёфт: {leaves.strftime('%d.%m %H:%M')}"
        )
        booking.hidden_for_passenger = False
    db.session.commit()
    socketio.emit('trip_updated', trip.to_dict())
    for booking in waiting:
        _emit_to_passenger('booking_decision', booking, booking.to_dict())
        send_push(
            booking.passenger_uid,
            'Вақти сафар тағйир ёфт',
            f'{booking.from_location} → {booking.to_location}. '
            f'{booking.decision_message}',
            {'type': 'alert', 'event': 'departure_changed', 'booking_id': booking.id},
        )
    return {'ok': True, 'trip': trip.to_dict(include_phone=True)}, 200


def _complete_trip_for_owner(trip_id, owner_uid):
    trip = Trip.query.filter_by(id=trip_id).with_for_update().first()
    if trip is None:
        return None, None, False, ({'ok': False, 'error': 'Сафар ёфт нашуд'}, 404)
    if trip.owner_uid != owner_uid:
        return None, None, False, ({'ok': False, 'error': 'Иҷозат нест'}, 403)

    earning = Earning.query.filter_by(trip_id=trip.id).first()
    if trip.status == 'completed':
        if earning is None:
            return None, None, False, ({'ok': False, 'error': 'Сабти анҷоми сафар ёфт нашуд'}, 409)
        return trip, earning, False, None
    if trip.status not in {'active', 'booked'}:
        return None, None, False, ({'ok': False, 'error': 'Ин сафарро анҷом додан мумкин нест'}, 409)
    if trip.started_at is None:
        return None, None, False, ({'ok': False, 'error': 'Сафар ҳанӯз оғоз нашудааст'}, 409)

    price_per_seat = max(int(trip.price or 0), 0)
    seats = trip.street_passengers or 0
    fares = price_per_seat * seats
    for booking in Booking.query.filter_by(
        trip_id=trip.id, status='approved', no_show=False
    ):
        seats += booking.requested_seats or 0
        fares += (booking.seat_price or price_per_seat) * (booking.requested_seats or 0)
    completed_at = datetime.utcnow()
    _driver_stat(owner_uid).completed += 1
    trip.status = 'completed'
    trip.completed_at = completed_at
    earning = Earning(
        trip_id=trip.id,
        driver_id=trip.driver_id,
        owner_uid=owner_uid,
        from_location=trip.from_location,
        to_location=trip.to_location,
        seats=seats,
        price_per_seat=price_per_seat,
        amount=fares + (trip.parcel_price or 0) * Booking.query.filter_by(
            trip_id=trip.id, status='approved', kind='parcel'
        ).count(),
        created_at=completed_at,
    )
    db.session.add(earning)
    try:
        db.session.commit()
    except IntegrityError:
        db.session.rollback()
        trip = db.session.get(Trip, trip_id)
        earning = Earning.query.filter_by(trip_id=trip_id).first()
        if trip is not None and trip.owner_uid == owner_uid and earning is not None:
            return trip, earning, False, None
        return None, None, False, ({'ok': False, 'error': 'Ҳангоми анҷоми сафар ихтилоф рӯй дод'}, 409)
    return trip, earning, True, None


def _emit_to_passenger(event, booking, payload):
    """Send a private event only to the account that made the booking."""
    if booking.passenger_uid:
        socketio.emit(event, payload, to=f'passenger:{booking.passenger_uid}')


def _emit_trip_completed(trip, earning):
    payload = {
        'trip_id': trip.id,
        'driver_id': trip.driver_id,
        'completed_at': earning.created_at.isoformat() + 'Z',
    }
    for booking in Booking.query.filter_by(
        trip_id=trip.id, status='approved', kind='seat'
    ).all():
        _emit_to_passenger(
            'trip_completed', booking,
            {**payload, 'booking_id': booking.id, 'driver_name': trip.driver_name},
        )
    socketio.emit('trip_completed', payload, room=f'driver:{trip.owner_uid}')


@app.route('/api/trips/<trip_id>/street-passengers', methods=['POST'])
def street_passengers_rest(trip_id):
    """Take (+1) or give back (-1) a seat for someone who did not book."""
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error
    delta = (request.get_json(silent=True) or {}).get('delta')
    if type(delta) is not int or delta not in (1, -1):
        return {'ok': False, 'error': 'Маълумоти дархост нодуруст аст'}, 400
    trip = Trip.query.filter_by(id=trip_id).with_for_update().first()
    if trip is None:
        return {'ok': False, 'error': 'Сафар ёфт нашуд'}, 404
    if trip.owner_uid != owner_uid:
        return {'ok': False, 'error': 'Иҷозат нест'}, 403
    if trip.status not in {'active', 'booked'}:
        return {'ok': False, 'error': 'Ин сафарро анҷом додан мумкин нест'}, 409
    if delta == 1 and trip.available_seats < 1:
        return {'ok': False, 'error': 'Ҷойи холӣ нест'}, 409
    if delta == -1 and not trip.street_passengers:
        return {'ok': False, 'error': 'Мусофири кӯча нест'}, 409
    trip.street_passengers = (trip.street_passengers or 0) + delta
    trip.available_seats -= delta
    trip.status = 'active' if trip.available_seats > 0 else 'booked'
    db.session.commit()
    socketio.emit('trip_updated', trip.to_dict())
    return {'ok': True, 'trip': trip.to_dict()}, 200


@app.route('/api/trips/<trip_id>/complete', methods=['POST'])
def complete_trip_rest(trip_id):
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error
    trip, earning, created, error = _complete_trip_for_owner(trip_id, owner_uid)
    if error:
        return error
    if created:
        _emit_trip_completed(trip, earning)
    return {'ok': True, **earning.to_dict()}, 200


@app.route('/api/earnings', methods=['GET'])
@app.route('/api/drivers/<driver_id>/earnings', methods=['GET'])
def get_driver_earnings(driver_id=None):
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error

    period = request.args.get('period', 'all').strip().lower()
    now = datetime.now(timezone.utc).astimezone(timezone(timedelta(hours=5)))
    start = None
    end = None
    if period == 'day':
        start = now.replace(hour=0, minute=0, second=0, microsecond=0)
        end = start + timedelta(days=1)
    elif period == 'week':
        today = now.replace(hour=0, minute=0, second=0, microsecond=0)
        start = today - timedelta(days=today.weekday())
        end = start + timedelta(days=7)
    elif period == 'month':
        start = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
        end = (
            start.replace(year=start.year + 1, month=1)
            if start.month == 12
            else start.replace(month=start.month + 1)
        )
    elif period == 'year':
        start = now.replace(month=1, day=1, hour=0, minute=0, second=0, microsecond=0)
        end = start.replace(year=start.year + 1)
    elif period != 'all':
        return {'ok': False, 'error': 'Давраи даромад нодуруст аст'}, 400

    query = Earning.query.filter_by(owner_uid=owner_uid)
    if start is not None:
        start_utc = start.astimezone(timezone.utc).replace(tzinfo=None)
        end_utc = end.astimezone(timezone.utc).replace(tzinfo=None)
        query = query.filter(Earning.created_at >= start_utc)
        query = query.filter(Earning.created_at < end_utc)
    earnings = query.order_by(Earning.created_at.desc()).all()
    rows = [earning.to_dict() for earning in earnings]
    return {'total': sum(row['amount'] for row in rows), 'trips': rows}, 200


@app.route('/api/earnings/<trip_id>', methods=['DELETE'])
def delete_driver_earning(trip_id):
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    earning = Earning.query.filter_by(
        trip_id=trip_id,
        owner_uid=owner_uid,
    ).first()
    if earning is None:
        return {'ok': True, 'deleted': False}, 200
    db.session.delete(earning)
    db.session.commit()
    return {'ok': True, 'deleted': True}, 200


@app.route('/api/trips/search', methods=['GET'])
def search_trips_rest():
    """Search active trips by from/to location (case-insensitive partial match)."""
    expire_stale_bookings()
    from_loc = request.args.get('from', '').strip()
    to_loc = request.args.get('to', '').strip()
    query = Trip.query.filter_by(status='active')
    if from_loc:
        query = query.filter(Trip.from_location.ilike(f'%{from_loc}%'))
    if to_loc:
        query = query.filter(Trip.to_location.ilike(f'%{to_loc}%'))
    trips = query.order_by(Trip.departure_time.asc()).all()
    return {'trips': [t.to_dict() for t in trips if not _has_departed(t)]}, 200


@app.route('/api/trips/<trip_id>/book', methods=['POST'])
def book_trip_rest(trip_id):
    """Older booking address. A seat is taken only when the driver approves."""
    passenger_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    data = request.get_json(silent=True)
    data = data if isinstance(data, dict) else {}
    result, error = _create_booking(
        {**data, 'trip_id': trip_id}, passenger_uid=passenger_uid
    )
    if error:
        status = 404 if error == 'Сафар ёфт нашуд' else 409
        return {'ok': False, 'error': error}, status
    return {'ok': True, **result}, 201


# What the driver reads about where the passenger gets into the car.
PICKUP_TEXTS = {
    'station': 'Ба вокзал меояд',
    'home': 'Аз хона гирифтан лозим',
}


BLOCKED_TEXT = 'Бо ин корбар брон кардан мумкин нест'
REPORT_REASONS = ('rude', 'danger', 'fraud', 'other')
MAX_REPORTS_PER_DAY = 10

# A request the driver does not answer in this time is closed.
ANSWER_TIME = timedelta(minutes=15)
EXPIRED_TEXT = 'Ронанда дар 15 дақиқа ҷавоб надод. Мошини дигарро интихоб кунед.'
MAX_REQUESTS_PER_TRIP = 3
CANCEL_REASONS = {
    'plans': 'Нақшаам тағйир ёфт',
    'other_car': 'Мошини дигар ёфтам',
    'driver': 'Бо ронанда мувофиқ нашудем',
    'other': 'Сабаби дигар',
}


def expire_stale_bookings():
    """Close the requests nobody answered. Each passenger is told once.

    Called before bookings or seats are read, so it also works after the
    server has slept.
    """
    stale = Booking.query.filter(
        Booking.status == 'pending',
        Booking.created_at < datetime.utcnow() - ANSWER_TIME,
    ).with_for_update(skip_locked=True).all()
    if not stale:
        return
    for booking in stale:
        booking.status = 'rejected'
        booking.decision_message = EXPIRED_TEXT
        booking.hidden_for_passenger = False
    db.session.commit()
    for booking in stale:
        _emit_to_passenger('booking_decision', booking, booking.to_dict())
        send_push(
            booking.passenger_uid, 'Ронанда ҷавоб надод', EXPIRED_TEXT,
            {'type': 'alert', 'event': 'booking_decision', 'booking_id': booking.id},
        )
        trip = db.session.get(Trip, booking.trip_id)
        if trip is not None:
            socketio.emit('trip_updated', trip.to_dict())


def _expire_in_app_context():
    with app.app_context():
        try:
            expire_stale_bookings()
        except Exception:
            db.session.rollback()
            logger.exception('Could not close unanswered requests.')


def _schedule_expiry():
    """Tell the passenger on time even if nobody opens the app."""
    timer = threading.Timer(
        ANSWER_TIME.total_seconds() + 1, _expire_in_app_context
    )
    timer.daemon = True
    timer.start()


def _create_booking(data, passenger_uid):
    """Persist a booking and notify connected drivers after commit."""
    expire_stale_bookings()
    if not isinstance(data, dict):
        return None, 'Маълумоти дархост нодуруст аст'
    trip_id = str(data.get('trip_id', '')).strip()
    # Locked, so two passengers cannot take the same place at once.
    trip = db.session.get(Trip, trip_id, with_for_update=True) if trip_id else None
    if not trip:
        return None, 'Сафар ёфт нашуд'

    passenger_phone = str(data.get('passenger_phone', '')).strip()
    if not passenger_phone:
        return None, 'Рақами телефони мусофир лозим аст'
    if is_blocked(passenger_uid, trip.owner_uid):
        return None, BLOCKED_TEXT
    # Without places, as from older apps, it is the whole route.
    whole = not data.get('from_location') and not data.get('to_location')
    part = trip_part(
        trip,
        trip.from_location if whole else data.get('from_location') or '',
        trip.to_location if whole else data.get('to_location') or '',
    )
    if part is None:
        if not whole:
            return None, 'Ин мошин дар ин масир намеравад'
        part = {
            'from_location': trip.from_location,
            'to_location': trip.to_location,
            'price': trip.price,
        }
    parcel = data.get('parcel')
    kind = 'seat' if parcel is None else 'parcel'
    earlier = Booking.query.filter_by(
        trip_id=trip.id,
        passenger_phone=passenger_phone,
        kind=kind,
    ).all()
    # A cancelled or unanswered request may be sent again, but not endlessly.
    duplicate = any(
        item.status != 'cancelled' and item.decision_message != EXPIRED_TEXT
        for item in earlier
    ) or len(earlier) >= MAX_REQUESTS_PER_TRIP
    if duplicate:
        return None, 'Шумо аллакай дархост фиристодед, лутфан мунтазир монед.'
    if kind == 'parcel':
        return _create_parcel(trip, data, parcel, passenger_uid, part)

    seats = data.get('seats') or []
    if not isinstance(seats, list) or any(
        code not in SEAT_CODES for code in seats
    ) or len(set(seats)) != len(seats):
        return None, 'Маълумоти дархост нодуруст аст'
    if set(seats) & set(seat_usage(trip.id)[0]):
        return None, 'Ин ҷой аллакай банд аст'
    try:
        requested_seats = len(seats) or int(data.get('requested_seats', 1))
    except (TypeError, ValueError):
        requested_seats = 0
    if requested_seats < 1:
        return None, 'Шумораи ҷойҳо нодуруст аст'
    pending_seats = db.session.query(
        db.func.coalesce(db.func.sum(Booking.requested_seats), 0)
    ).filter_by(trip_id=trip.id, status='pending').scalar()
    if trip.status != 'active' or trip.available_seats - int(pending_seats or 0) < requested_seats:
        return None, 'Дар ин сафар ҷойи холӣ намондааст'

    # Older app versions send no choice.
    pickup = str(data.get('pickup') or '').strip()
    if pickup not in PICKUP_TEXTS:
        pickup = ''

    booking = Booking(
        trip_id=trip.id,
        driver_id=trip.driver_id,
        passenger_name=str(data.get('passenger_name', '')).strip(),
        passenger_phone=passenger_phone,
        passenger_uid=passenger_uid,
        from_location=part['from_location'],
        to_location=part['to_location'],
        requested_seats=requested_seats,
        seat_price=part['price'],
        seats=','.join(seats),
        pickup=pickup,
    )
    db.session.add(booking)
    db.session.commit()
    _schedule_expiry()
    socketio.emit('trip_updated', trip.to_dict())
    if trip.owner_uid:
        socketio.emit('passenger_booked', booking.to_dict(for_driver=True), to=f'driver:{trip.owner_uid}')
    send_push(
        trip.owner_uid,
        'Дархости нави брон',
        f'{booking.passenger_name or booking.passenger_phone}: '
        f'{booking.requested_seats} ҷой мехоҳад'
        + (
            f". {part['from_location']} → {part['to_location']}, {part['price']} сомонӣ"
            if trip.stops else ''
        )
        + (f'. {PICKUP_TEXTS[pickup]}' if pickup else ''),
        {'type': 'alert', 'event': 'booking_request', 'booking_id': booking.id},
    )
    return {'booking': booking.to_dict(), 'trip': trip.to_dict()}, None


def _create_parcel(trip, data, parcel, passenger_uid, part):
    """A request to carry a parcel. It holds no seat."""
    if not isinstance(parcel, dict):
        return None, 'Маълумоти дархост нодуруст аст'
    if trip.status != 'active' or not trip.parcel_price:
        return None, 'Ин ронанда посылка намегирад'
    description = str(parcel.get('description') or '').strip()[:200]
    receiver_name = str(parcel.get('receiver_name') or '').strip()[:128]
    receiver_phone = str(parcel.get('receiver_phone') or '').strip()[:32]
    if not description or not receiver_name or len(
        _last_nine_digits(receiver_phone)
    ) < 9:
        return None, 'Маълумоти посылкаро пурра нависед'
    if parcel.get('accept_rules') is not True:
        return None, 'Тасдиқ кунед, ки чизи манъшуда намефиристед'

    booking = Booking(
        trip_id=trip.id,
        driver_id=trip.driver_id,
        passenger_name=str(data.get('passenger_name', '')).strip(),
        passenger_phone=str(data.get('passenger_phone', '')).strip(),
        passenger_uid=passenger_uid,
        from_location=part['from_location'],
        to_location=part['to_location'],
        requested_seats=0,
        kind='parcel',
        parcel_description=description,
        receiver_name=receiver_name,
        receiver_phone=receiver_phone,
    )
    db.session.add(booking)
    db.session.commit()
    _schedule_expiry()
    if trip.owner_uid:
        socketio.emit('passenger_booked', booking.to_dict(for_driver=True), to=f'driver:{trip.owner_uid}')
    send_push(
        trip.owner_uid,
        'Дархости посылка',
        f'{booking.passenger_name or booking.passenger_phone}: посылка — {description}',
        {'type': 'alert', 'event': 'booking_request', 'booking_id': booking.id},
    )
    return {'booking': booking.to_dict(), 'trip': trip.to_dict()}, None


def _booking_list(bookings, for_driver=False):
    """Serialize bookings with the trip and review state the app needs."""
    trip_ids = {booking.trip_id for booking in bookings}
    booking_ids = {booking.id for booking in bookings}
    trip_statuses = dict(
        db.session.query(Trip.id, Trip.status).filter(Trip.id.in_(trip_ids)).all()
    )
    reviewed_ids = {
        booking_id for (booking_id,) in db.session.query(Review.booking_id).filter(
            Review.booking_id.in_(booking_ids)
        )
    }
    return [{
        **booking.to_dict(for_driver=for_driver),
        'trip_status': trip_statuses.get(booking.trip_id),
        'review_submitted': booking.id in reviewed_ids,
    } for booking in bookings]


@app.route('/api/bookings', methods=['GET'])
def get_bookings_rest():
    expire_stale_bookings()
    driver_id = request.args.get('driver_id', '').strip()
    passenger_phone = request.args.get('passenger_phone', '').strip()
    if 'driver_id' in request.args:
        owner_uid, auth_error = _firebase_uid_from_request()
        if auth_error:
            return _api_error('AUTH_REQUIRED', 'Барои идома ҳамчун ронанда ворид шавед.', 401)
        eligibility_error = _driver_eligibility_error(owner_uid)
        if eligibility_error:
            return eligibility_error
        owned_trip_ids = db.session.query(Trip.id).filter_by(owner_uid=owner_uid).subquery()
        # A deleted ride stays reachable while something left in it is asked for.
        earned_trip_ids = db.session.query(Earning.trip_id).filter_by(owner_uid=owner_uid)
        bookings = Booking.query.filter(
            db.or_(
                Booking.trip_id.in_(owned_trip_ids),
                db.and_(Booking.trip_id.in_(earned_trip_ids), Booking.lost_item != ''),
            ),
            Booking.hidden_for_driver.is_(False),
        ).order_by(
            Booking.created_at.desc()
        ).all()
        return {'bookings': _booking_list(bookings, for_driver=True)}, 200
    if not passenger_phone:
        return {'bookings': []}, 200
    # A phone number is not proof of identity: only return the bookings that
    # were made by the signed-in account.
    passenger_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    bookings = Booking.query.filter_by(
        passenger_uid=passenger_uid,
        passenger_phone=passenger_phone,
        hidden_for_passenger=False,
    ).order_by(Booking.created_at.desc()).all()
    return {'bookings': _booking_list(bookings)}, 200


@app.route('/api/bookings', methods=['POST'])
def create_booking_rest():
    passenger_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    result, error = _create_booking(
        request.get_json(silent=True) or {}, passenger_uid=passenger_uid
    )
    if error:
        status = 404 if error == 'Сафар ёфт нашуд' else 409
        return {'ok': False, 'error': error}, status
    return {'ok': True, **result}, 201


@app.route('/api/bookings', methods=['DELETE'])
def delete_bookings_rest():
    """Clear the caller's Messages page. The bookings themselves are kept."""
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return _api_error('AUTH_REQUIRED', 'Барои идома ворид шавед.', 401)
    driver_id = request.args.get('driver_id', '').strip()
    passenger_phone = request.args.get('passenger_phone', '').strip()
    if bool(driver_id) == bool(passenger_phone):
        return _api_error('INVALID_BOOKING_OWNER', 'Соҳиби бронро интихоб кунед.', 400)
    if driver_id:
        eligibility_error = _driver_eligibility_error(owner_uid)
        if eligibility_error:
            return eligibility_error
        owned_trip_ids = db.session.query(Trip.id).filter_by(owner_uid=owner_uid)
        # A request without an answer holds seats, so the driver keeps seeing it.
        bookings = Booking.query.filter(
            Booking.trip_id.in_(owned_trip_ids),
            Booking.hidden_for_driver.is_(False),
            Booking.status != 'pending',
        ).all()
        for booking in bookings:
            booking.hidden_for_driver = True
    else:
        bookings = Booking.query.filter_by(
            passenger_uid=owner_uid,
            passenger_phone=passenger_phone,
            hidden_for_passenger=False,
        ).all()
        for booking in bookings:
            booking.hidden_for_passenger = True
    deleted = len(bookings)
    db.session.commit()
    return {'ok': True, 'deleted': deleted}, 200


@app.route('/api/bookings/<booking_id>/decision', methods=['POST'])
def decide_booking_rest(booking_id):
    """Driver accepts or rejects a passenger booking."""
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return _api_error('AUTH_REQUIRED', 'Барои идома ҳамчун ронанда ворид шавед.', 401)
    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error
    data = request.get_json(silent=True) or {}
    decision = str(data.get('decision', '')).strip().lower()
    expire_stale_bookings()
    booking = Booking.query.filter_by(id=booking_id).with_for_update().first()
    if booking is None:
        return {'ok': False, 'error': 'Брон ёфт нашуд'}, 404
    booking_trip = Trip.query.filter_by(id=booking.trip_id).with_for_update().first()
    if booking_trip is None or booking_trip.owner_uid != owner_uid:
        return {'ok': False, 'error': 'Ин брон ба шумо тааллуқ надорад'}, 403
    if decision not in ('approved', 'rejected'):
        return {'ok': False, 'error': 'Ҷавоби нодуруст'}, 400
    if booking.status != 'pending':
        return {'ok': False, 'error': 'Ба ин дархост аллакай ҷавоб дода шудааст'}, 409

    trip = db.session.get(Trip, booking.trip_id)
    parcel = booking.kind == 'parcel'
    if decision == 'approved' and parcel:
        if trip is None or trip.status not in {'active', 'booked'}:
            return {'ok': False, 'error': 'Ин сафарро анҷом додан мумкин нест'}, 409
    elif decision == 'approved':
        if trip is None or trip.status != 'active' or trip.available_seats < booking.requested_seats:
            return {'ok': False, 'error': 'Ҷойҳои кофӣ дар мошин намонд'}, 409
        trip.available_seats -= booking.requested_seats
        if trip.available_seats == 0:
            trip.status = 'booked'

    booking.status = decision
    booking.hidden_for_passenger = False
    booking.decision_message = (
        'Аъло, шумо ҷойро аллакай брон кардед, метавонед ба терминал ҳозир шавед.'
        if decision == 'approved'
        else 'Ба шумо рафтан иҷозат дода нашуд.'
    )
    if parcel:
        booking.decision_message = (
            'Ронанда посылкаи шуморо қабул кард.' if decision == 'approved'
            else 'Ронанда посылкаро қабул накард.'
        )
    if decision == 'rejected':
        pass
    db.session.commit()
    payload = booking.to_dict()
    if trip is not None:
        socketio.emit('trip_updated', trip.to_dict())
    _emit_to_passenger('booking_decision', booking, payload)
    send_push(
        booking.passenger_uid,
        'Ҷавоби ронанда',
        booking.decision_message or booking.status,
        {'type': 'alert', 'event': 'booking_decision', 'booking_id': booking.id},
    )
    return {
        'ok': True,
        'booking': booking.to_dict(for_driver=True),
        'trip': trip.to_dict(include_phone=True) if trip is not None else None,
    }, 200


@app.route('/api/bookings/<booking_id>/cancel', methods=['POST'])
def cancel_booking_rest(booking_id):
    """A passenger takes back their own request or booking."""
    passenger_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    reason = (request.get_json(silent=True) or {}).get('reason')
    if not isinstance(reason, str) or reason not in CANCEL_REASONS:
        return {'ok': False, 'error': 'Маълумоти дархост нодуруст аст'}, 400
    expire_stale_bookings()
    booking = Booking.query.filter_by(
        id=booking_id, passenger_uid=passenger_uid
    ).with_for_update().first()
    if booking is None:
        return {'ok': False, 'error': 'Брон ёфт нашуд'}, 404
    if booking.status not in ('pending', 'approved'):
        return {'ok': False, 'error': 'Ин бронро бекор кардан мумкин нест'}, 409
    trip = Trip.query.filter_by(id=booking.trip_id).with_for_update().first()
    if booking.status == 'approved' and trip is not None:
        if trip.status == 'completed' or trip.started_at or _has_departed(trip):
            return {'ok': False, 'error': 'Сафар аллакай оғоз шудааст'}, 409
        if booking.kind != 'parcel':
            trip.available_seats += booking.requested_seats
            trip.status = 'active'
    booking.status = 'cancelled'
    booking.cancel_reason = reason
    booking.hidden_for_driver = False
    db.session.commit()
    if trip is not None:
        socketio.emit('trip_updated', trip.to_dict())
        send_push(
            trip.owner_uid, 'Мусофир бронро бекор кард',
            f'{booking.passenger_name or booking.passenger_phone}: '
            f'{CANCEL_REASONS[reason]}',
            {'type': 'alert', 'event': 'booking_cancelled'},
        )
    return {'ok': True, 'booking': booking.to_dict()}, 200


@app.route('/api/bookings/<booking_id>/no-show', methods=['POST'])
def no_show_rest(booking_id):
    """The driver marks, or unmarks, a passenger who did not come."""
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error
    value = (request.get_json(silent=True) or {}).get('no_show')
    if not isinstance(value, bool):
        return {'ok': False, 'error': 'Маълумоти дархост нодуруст аст'}, 400
    booking = Booking.query.filter_by(id=booking_id).with_for_update().first()
    if booking is None:
        return {'ok': False, 'error': 'Брон ёфт нашуд'}, 404
    trip = db.session.get(Trip, booking.trip_id)
    if trip is None or trip.owner_uid != owner_uid:
        return {'ok': False, 'error': 'Ин брон ба шумо тааллуқ надорад'}, 403
    if booking.status != 'approved' or booking.kind != 'seat':
        return {'ok': False, 'error': 'Танҳо мусофири тасдиқшударо қайд кардан мумкин аст'}, 409
    if not (trip.started_at or _has_departed(trip)):
        return {'ok': False, 'error': 'Вақти рафтан ҳанӯз нарасидааст'}, 409
    booking.no_show = value
    db.session.commit()
    return {'ok': True, 'booking': booking.to_dict(for_driver=True)}, 200


def _ride_owner_uid(booking):
    """The driver's account for a finished ride, or None while it goes on."""
    trip = db.session.get(Trip, booking.trip_id)
    if trip is not None:
        return trip.owner_uid if trip.status == 'completed' else None
    earning = Earning.query.filter_by(trip_id=booking.trip_id).first()
    return earning.owner_uid if earning else None


@app.route('/api/bookings/<booking_id>/lost-item', methods=['POST'])
def lost_item_rest(booking_id):
    """The passenger asks the driver about something left in the car."""
    passenger_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    data = request.get_json(silent=True)
    description = data.get('description') if isinstance(data, dict) else None
    description = description.strip()[:200] if isinstance(description, str) else ''
    if not description:
        return {'ok': False, 'error': 'Нависед, ки чӣ мондааст'}, 400
    booking = Booking.query.filter_by(id=booking_id).with_for_update().first()
    if booking is None or booking.passenger_uid != passenger_uid:
        return {'ok': False, 'error': 'Иҷозат нест'}, 403
    owner_uid = _ride_owner_uid(booking)
    if (booking.kind != 'seat' or booking.status != 'approved' or booking.no_show
            or owner_uid is None):
        return {'ok': False, 'error': 'Сафар ҳоло анҷом наёфтааст'}, 409
    if booking.lost_item_status:
        return {'ok': False, 'error': 'Шумо аллакай хабар додаед'}, 409
    if is_blocked(passenger_uid, owner_uid):
        return {'ok': False, 'error': 'Бо ин корбар тамос гирифтан мумкин нест'}, 409
    booking.lost_item = description
    booking.lost_item_status = 'open'
    booking.hidden_for_driver = False
    db.session.commit()
    send_push(
        owner_uid, 'Дар мошин чизе мондааст',
        f'{booking.passenger_name or booking.passenger_phone}: {description}',
        {'type': 'alert', 'event': 'lost_item', 'booking_id': booking.id},
    )
    return {'ok': True, 'booking': booking.to_dict()}, 200


@app.route('/api/bookings/<booking_id>/lost-item/reply', methods=['POST'])
def lost_item_reply_rest(booking_id):
    """The driver says whether the forgotten thing is in the car."""
    uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    eligibility_error = _driver_eligibility_error(uid)
    if eligibility_error:
        return eligibility_error
    found = (request.get_json(silent=True) or {}).get('found')
    if not isinstance(found, bool):
        return {'ok': False, 'error': 'Маълумоти дархост нодуруст аст'}, 400
    booking = Booking.query.filter_by(id=booking_id).with_for_update().first()
    if booking is None:
        return {'ok': False, 'error': 'Брон ёфт нашуд'}, 404
    if _ride_owner_uid(booking) != uid:
        return {'ok': False, 'error': 'Ин брон ба шумо тааллуқ надорад'}, 403
    if not booking.lost_item_status:
        return {'ok': False, 'error': 'Дар ин бора хабаре нест'}, 409
    booking.lost_item_status = 'found' if found else 'not_found'
    booking.hidden_for_passenger = False
    db.session.commit()
    _emit_to_passenger('booking_message', booking, booking.to_dict())
    send_push(
        booking.passenger_uid,
        'Чизи шумо ёфт шуд' if found else 'Чизи шумо ёфт нашуд',
        'Бо ронанда тамос гиред.' if found else 'Ронанда онро дар мошин наёфт.',
        {'type': 'alert', 'event': 'lost_item', 'booking_id': booking.id},
    )
    return {'ok': True, 'booking': booking.to_dict(for_driver=True)}, 200


@app.route('/api/bookings/<booking_id>/message', methods=['POST'])
def message_booking_rest(booking_id):
    """Driver sends a message to the passenger of one booking."""
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error
    booking = db.session.get(Booking, booking_id)
    trip = db.session.get(Trip, booking.trip_id) if booking else None
    if trip is None or trip.owner_uid != owner_uid:
        return {'ok': False, 'error': 'Иҷозат нест'}, 403
    data = request.get_json(silent=True)
    message = str(data.get('message') or '').strip() if isinstance(data, dict) else ''
    if not message:
        return {'ok': False, 'error': 'Паёмро нависед'}, 400
    if is_blocked(owner_uid, booking.passenger_uid):
        return {'ok': False, 'error': 'Бо ин корбар тамос гирифтан мумкин нест'}, 409
    booking.driver_message = message[:500]
    booking.hidden_for_passenger = False
    db.session.commit()
    payload = booking.to_dict()
    _emit_to_passenger('booking_message', booking, payload)
    send_push(
        booking.passenger_uid,
        'Паёми ронанда',
        booking.driver_message,
        {'type': 'alert', 'event': 'booking_message', 'booking_id': booking.id},
    )
    return {'ok': True, 'booking': booking.to_dict(for_driver=True)}, 200


def _other_side(uid, booking_id, trip_id):
    """The account [uid] is complaining about, or None when not theirs to name.

    Account ids never leave the server, so the other side is found through a
    booking of the two, or a passenger names a trip's driver.
    """
    if booking_id:
        booking = db.session.get(Booking, booking_id)
        if booking is None:
            return None
        trip = db.session.get(Trip, booking.trip_id)
        earning = Earning.query.filter_by(trip_id=booking.trip_id).first()
        owner = (trip.owner_uid if trip else None) or (
            earning.owner_uid if earning else None)
        if uid == booking.passenger_uid:
            return owner
        return booking.passenger_uid if uid == owner else None
    trip = db.session.get(Trip, trip_id) if trip_id else None
    return trip.owner_uid if trip and trip.owner_uid != uid else None


def _close_requests_between(blocker_uid, blocked_uid):
    """Unanswered requests between the two are closed. The caller commits."""
    closed = []
    for booking in Booking.query.filter(
        Booking.status == 'pending',
        Booking.passenger_uid.in_((blocker_uid, blocked_uid)),
    ).all():
        trip = db.session.get(Trip, booking.trip_id)
        if trip is None or {trip.owner_uid, booking.passenger_uid} != {blocker_uid, blocked_uid}:
            continue
        if booking.passenger_uid == blocker_uid:
            booking.status, booking.cancel_reason = 'cancelled', 'driver'
        else:
            booking.status = 'rejected'
            booking.decision_message = 'Ба шумо рафтан иҷозат дода нашуд.'
            booking.hidden_for_passenger = False
        closed.append((booking, trip))
    return closed


@app.route('/api/reports', methods=['POST'])
def create_report_rest():
    """Report, and optionally block, the other side of a ride."""
    uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    data = request.get_json(silent=True)
    data = data if isinstance(data, dict) else {}
    reason = data.get('reason')
    if reason not in REPORT_REASONS:
        return {'ok': False, 'error': 'Маълумоти дархост нодуруст аст'}, 400
    booking_id = str(data.get('booking_id') or '')[:36]
    trip_id = str(data.get('trip_id') or '')[:36]
    other = _other_side(uid, booking_id, trip_id)
    if not other:
        return {'ok': False, 'error': 'Брон ёфт нашуд'}, 404
    recent = UserReport.query.filter(
        UserReport.reporter_uid == uid,
        UserReport.created_at >= datetime.utcnow() - timedelta(days=1),
    ).count()
    if recent >= MAX_REPORTS_PER_DAY:
        return {'ok': False, 'error': 'Имрӯз шикоятҳо бисёр шуданд'}, 429

    db.session.add(UserReport(
        reporter_uid=uid, reported_uid=other, booking_id=booking_id,
        trip_id=trip_id, reason=reason,
        note=str(data.get('note') or '').strip()[:300],
    ))
    block, closed = None, []
    if data.get('block') is True:
        keys = {'blocker_uid': uid, 'blocked_uid': other}
        block = UserBlock.query.filter_by(**keys).first()
        if block is None:
            block = UserBlock(**keys)
            db.session.add(block)
        closed = _close_requests_between(uid, other)
    db.session.commit()
    for booking, trip in closed:
        socketio.emit('trip_updated', trip.to_dict())
        _emit_to_passenger('booking_decision', booking, booking.to_dict())
    return {'ok': True, 'block_id': block.id if block else ''}, 201


@app.route('/api/blocks/<block_id>', methods=['DELETE'])
def remove_block_rest(block_id):
    uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    UserBlock.query.filter_by(id=block_id, blocker_uid=uid).delete()
    db.session.commit()
    return {'ok': True}, 200


@app.route('/api/admin/reports', methods=['GET'])
@require_admin
def list_admin_reports():
    """The newest 100 complaints, with both sides named."""
    def person(uid):
        profile = db.session.get(UserProfile, uid)
        if profile is None:
            return {'name': '', 'phone': ''}
        name = f"{profile.first_name or ''} {profile.last_name or ''}".strip()
        return {'name': name, 'phone': profile.phone or ''}

    reports = UserReport.query.order_by(UserReport.created_at.desc()).limit(100)
    return {'reports': [{
        'id': report.id,
        'reason': report.reason,
        'note': report.note,
        'created_at': report.created_at.isoformat() + 'Z',
        'reporter_uid': report.reporter_uid,
        'reporter': person(report.reporter_uid),
        'reported_uid': report.reported_uid,
        'reported': person(report.reported_uid),
    } for report in reports]}, 200


@app.route('/api/reviews', methods=['POST'])
def create_review_rest():
    """Passenger reviews the driver once after a completed trip."""
    passenger_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    data = request.get_json(silent=True)
    data = data if isinstance(data, dict) else {}
    booking = db.session.get(Booking, str(data.get('booking_id') or '').strip())
    if booking is None or booking.passenger_uid != passenger_uid:
        return {'ok': False, 'error': 'Иҷозат нест'}, 403
    trip = db.session.get(Trip, booking.trip_id)
    if (booking.kind != 'seat' or booking.status != 'approved' or booking.no_show
            or trip is None or trip.status != 'completed'):
        return {'ok': False, 'error': 'Сафар ҳоло анҷом наёфтааст'}, 409
    try:
        rating = int(data.get('rating'))
    except (TypeError, ValueError):
        rating = 0
    if not 1 <= rating <= 5:
        return {'ok': False, 'error': 'Баҳо бояд аз 1 то 5 бошад'}, 400
    review = Review(
        trip_id=trip.id,
        booking_id=booking.id,
        driver_id=trip.driver_id,
        passenger_phone=booking.passenger_phone,
        rating=rating,
        text=str(data.get('text') or '').strip()[:1000],
    )
    db.session.add(review)
    try:
        db.session.commit()
    except IntegrityError:
        db.session.rollback()
        return {'ok': False, 'error': 'Шумо аллакай баҳо додаед'}, 409
    average = db.session.query(db.func.avg(Review.rating)).filter_by(
        driver_id=trip.driver_id
    ).scalar()
    payload = {
        'driver_id': trip.driver_id,
        'driver_phone': trip.driver_phone,
        'rating': float(average),
        'review': review.to_dict(),
    }
    socketio.emit('review_created', payload, to=f'driver:{trip.owner_uid}')
    return {'ok': True, **payload}, 201


TRIP_CANCELLED_TEXT = 'Ронанда ин сафарро бекор кард.'


def _driver_stat(uid):
    """The driver's counters, started from the earlier earnings. Caller commits."""
    stat = db.session.get(DriverStat, uid)
    if stat is None:
        completed, cancelled = driver_record(uid)
        stat = DriverStat(uid=uid, completed=completed, cancelled=cancelled)
        db.session.add(stat)
    return stat


def _delete_trip(trip):
    """Delete a trip and tell the passengers who were waiting for it."""
    trip_id = str(trip.id)
    cancelled = []
    if trip.status != 'completed':
        cancelled = Booking.query.filter(
            Booking.trip_id == trip.id,
            Booking.status.in_(('pending', 'approved')),
        ).all()
    # Leaving accepted passengers before the ride counts against the driver.
    if (trip.owner_uid and trip.started_at is None and not _has_departed(trip)
            and any(booking.status == 'approved' for booking in cancelled)):
        _driver_stat(trip.owner_uid).cancelled += 1
    for booking in cancelled:
        booking.status = 'rejected'
        booking.decision_message = TRIP_CANCELLED_TEXT
        booking.hidden_for_passenger = False
    db.session.delete(trip)
    db.session.commit()
    socketio.emit('trip_deleted', {'id': trip_id})
    for booking in cancelled:
        _emit_to_passenger('booking_decision', booking, booking.to_dict())
        send_push(
            booking.passenger_uid,
            'Сафар бекор шуд',
            TRIP_CANCELLED_TEXT,
            {'type': 'alert', 'event': 'booking_decision', 'booking_id': booking.id},
        )


@app.route('/api/trips/<trip_id>', methods=['DELETE'])
def delete_trip_rest(trip_id):
    """PERMANENTLY delete a trip announcement (REST).

    This is the primary delete path used by the Flutter driver app: the row
    is removed from the database and a `trip_deleted` event is broadcast to
    ALL connected clients so every driver/passenger list updates instantly.
    """
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return _api_error('AUTH_REQUIRED', 'Барои идома ҳамчун ронанда ворид шавед.', 401)
    eligibility_error = _driver_eligibility_error(owner_uid)
    if eligibility_error:
        return eligibility_error
    trip = Trip.query.get(trip_id)
    if not trip:
        return {'ok': False, 'error': 'Сафар ёфт нашуд'}, 404
    if trip.owner_uid != owner_uid:
        return _api_error('NOT_AUTHORIZED', 'Ин сафар ба шумо тааллуқ надорад.', 403)
    _delete_trip(trip)
    logger.info(f'Trip deleted via REST: {trip_id}')
    return {'ok': True, 'id': str(trip_id)}, 200


@app.route('/api/health', methods=['GET'])
def health():
    """Health check endpoint for Render / uptime monitors."""
    return {
        'status': 'ok',
        'active_trips': Trip.query.filter_by(status='active').count(),
        'booking_notifications': 'durable-v2',
    }, 200


# ---------------------------------------------------------------------------
# Socket.IO events
# ---------------------------------------------------------------------------
@socketio.on('connect')
def handle_connect(auth=None):
    """Send the current list of active trips to the newly connected client."""
    logger.info(f'Client connected: {request.sid}')
    token = auth.get('token') if isinstance(auth, dict) else None
    if token:
        try:
            uid = _firebase_uid_for_token(str(token))
            join_room(f'passenger:{uid}')
            if _driver_is_approved(uid):
                join_room('approved_drivers')
                join_room(f'driver:{uid}')
        except Exception:
            # Guests may browse passenger trips but never receive ride offers.
            pass
    trips = Trip.query.filter_by(status='active').order_by(Trip.created_at.desc()).all()
    emit('trips_list', {'trips': [t.to_dict() for t in trips if not _has_departed(t)]})


@socketio.on('disconnect')
def handle_disconnect():
    logger.info(f'Client disconnected: {request.sid}')


@socketio.on('end_trip_broadcast')
def handle_end_trip_broadcast(data):
    data = data if isinstance(data, dict) else {}
    trip_id = str(data.get('trip_id', '')).strip()
    token = str(data.get('id_token', '')).strip()
    if not trip_id or not token:
        return {'ok': False, 'error': 'Trip and authentication are required'}
    try:
        owner_uid = _firebase_uid_for_token(token)
    except Exception:
        return {'ok': False, 'error': 'Иҷозат нест'}
    if _driver_eligibility_error(owner_uid):
        return {'ok': False, 'error': 'Тасдиқи ронанда лозим аст'}
    trip, earning, created, error = _complete_trip_for_owner(trip_id, owner_uid)
    if error:
        response, status = error
        return {'ok': False, 'error': response.get('error'), 'status': status}
    if created:
        _emit_trip_completed(trip, earning)
    return {'ok': True, **earning.to_dict()}


@socketio.on('post_trip')
def handle_post_trip(data):
    """Driver posts a new trip announcement.

    Expected payload:
        driver_id, driver_name, driver_phone,
        from_location, to_location, departure_time,
        price (int), available_seats (int)
    """
    token = (
        (data.get('token') or data.get('id_token'))
        if isinstance(data, dict)
        else None
    )
    if not token:
        emit('error', {'message': 'Барои идома ворид шавед'})
        return
    try:
        owner_uid = _firebase_uid_for_token(str(token))
    except Exception:
        emit('error', {'message': 'Барои идома ворид шавед'})
        return
    if not _driver_is_approved(owner_uid):
        emit('error', {'code': 'DRIVER_VERIFICATION_REQUIRED', 'message': 'Пеш аз оғози кор тасдиқи ронанда лозим аст'})
        return

    trip_data = {
        key: value for key, value in data.items()
        if key not in {'token', 'id_token'}
    }
    trip, error = _create_trip(
        trip_data,
        fallback_driver_id=request.sid,
        owner_uid=owner_uid,
    )
    if error:
        emit('error', {'message': error})
        return

    logger.info('Socket driver trip posted.')

    # Broadcast to ALL connected clients (including the poster)
    emit('new_trip', trip.to_dict(), broadcast=True)


@socketio.on('delete_trip')
def handle_delete_trip(data):
    """Driver deletes one of their trips.

    Expected payload: {'trip_id': '<uuid>'} (also accepts the bare id).
    The trip is removed from the database and `trip_deleted` with
    {'id': ...} is broadcast to ALL connected clients (drivers AND
    passengers) so their lists update in real time.
    """
    token = data.get('token') if isinstance(data, dict) else None
    if not token:
        emit('error', {'code': 'AUTH_REQUIRED', 'message': 'Барои идома ворид шавед'})
        return
    try:
        owner_uid = _firebase_uid_for_token(str(token))
    except Exception:
        emit('error', {'code': 'AUTH_REQUIRED', 'message': 'Барои идома ворид шавед'})
        return
    if not _driver_is_approved(owner_uid):
        emit('error', {'code': 'DRIVER_VERIFICATION_REQUIRED', 'message': 'Пеш аз оғози кор тасдиқи ронанда лозим аст'})
        return
    trip_id = None
    if isinstance(data, dict):
        trip_id = data.get('trip_id') or data.get('id')
    elif data is not None:
        trip_id = data

    trip_id = str(trip_id).strip() if trip_id is not None else ''
    if not trip_id:
        return {'ok': False, 'error': 'trip_id is required'}

    trip = Trip.query.get(trip_id)
    if not trip:
        return {'ok': False, 'error': 'Сафар ёфт нашуд'}
    if trip.owner_uid != owner_uid:
        return {'ok': False, 'error': 'Иҷозат нест'}

    _delete_trip(trip)
    logger.info(f'Trip deleted via socket: {trip_id}')
    return {'ok': True, 'id': trip_id}


@socketio.on('get_trips')
def handle_get_trips(data=None):
    """Return active trips, optionally filtered by from/to location.

    Optional payload:
        from (str): partial origin match
        to (str): partial destination match
    """
    query = Trip.query.filter_by(status='active')

    if isinstance(data, dict):
        from_filter = data.get('from', '').strip()
        to_filter = data.get('to', '').strip()
        if from_filter:
            query = query.filter(Trip.from_location.ilike(f'%{from_filter}%'))
        if to_filter:
            query = query.filter(Trip.to_location.ilike(f'%{to_filter}%'))

    trips = query.order_by(Trip.departure_time.asc()).all()
    emit('trips_list', {'trips': [t.to_dict() for t in trips if not _has_departed(t)]})


@socketio.on('book_trip')
def handle_book_trip(data):
    """Passenger books one seat on a trip.

    Expected payload:
        trip_id (str)
        passenger_name (str, optional)
        passenger_phone (str, optional)
    """
    if not isinstance(data, dict):
        emit('error', {'message': 'Маълумоти дархост нодуруст аст'})
        return

    token = str(data.get('token', '')).strip()
    if not token:
        return {'ok': False, 'error': 'Барои идома ворид шавед'}
    try:
        passenger_uid = _firebase_uid_for_token(token)
    except Exception:
        return {'ok': False, 'error': 'Иҷозат нест'}

    result, error = _create_booking(data, passenger_uid=passenger_uid)
    if error:
        emit('error', {'message': error})
        return
    booking = result['booking']
    trip = result['trip']

    logger.info('A passenger booking was created.')

    # Confirm to the booker
    emit('booking_confirmed', {
        'trip_id': trip['id'],
        'trip': trip,
        'passenger_name': booking['passenger_name'],
        'passenger_phone': booking['passenger_phone'],
    })

    # Broadcast updated trip to everyone so lists stay in sync
    emit('trip_updated', trip, broadcast=True)

    # Return an acknowledgement for clients that use Socket.IO booking
    # directly; REST clients already receive the persisted booking response.
    return {'ok': True, 'booking': booking, 'trip': trip}


# ---------------------------------------------------------------------------
# Legacy order events (kept so the older order-based screens keep working)
# ---------------------------------------------------------------------------
@socketio.on('new_order')
def handle_new_order(data):
    """Send a signed-in passenger's ride request to approved drivers."""
    if not isinstance(data, dict):
        emit('error', {'message': 'Маълумоти дархост нодуруст аст'})
        return
    token = data.get('token') or data.get('id_token')
    try:
        passenger_uid = _firebase_uid_for_token(str(token)) if token else None
    except Exception:
        passenger_uid = None
    if not passenger_uid:
        emit('error', {'code': 'AUTH_REQUIRED', 'message': 'Барои идома ворид шавед'})
        return
    order = {key: value for key, value in data.items() if key not in {'token', 'id_token'}}
    order['passenger_uid'] = passenger_uid
    if not order.get('order_id'):
        order['order_id'] = str(uuid.uuid4())
    socketio.emit('new_order', order, to='approved_drivers')


@socketio.on('accept_order')
def handle_accept_order(data):
    """Broadcast that a driver accepted an order."""
    if not isinstance(data, dict):
        return
    token = data.get('token') or data.get('id_token')
    if not token:
        emit('error', {'code': 'AUTH_REQUIRED', 'message': 'Барои идома ворид шавед'})
        return
    try:
        owner_uid = _firebase_uid_for_token(str(token))
    except Exception:
        emit('error', {'code': 'AUTH_REQUIRED', 'message': 'Барои идома ворид шавед'})
        return
    if not _driver_is_approved(owner_uid):
        emit('error', {'code': 'DRIVER_VERIFICATION_REQUIRED', 'message': 'Пеш аз оғози кор тасдиқи ронанда лозим аст'})
        return
    payload = {key: value for key, value in data.items() if key not in {'token', 'id_token', 'driver_id'}}
    payload['driver_id'] = owner_uid
    socketio.emit('accept_order', payload)


@socketio.on('update_location')
def handle_update_location(data):
    """Relay approved driver location updates without trusting client identity."""
    if not isinstance(data, dict):
        return
    token = data.get('token') or data.get('id_token')
    if not token:
        emit('error', {'code': 'AUTH_REQUIRED', 'message': 'Барои идома ворид шавед'})
        return
    try:
        owner_uid = _firebase_uid_for_token(str(token))
    except Exception:
        emit('error', {'code': 'AUTH_REQUIRED', 'message': 'Барои идома ворид шавед'})
        return
    if not _driver_is_approved(owner_uid):
        emit('error', {'code': 'DRIVER_VERIFICATION_REQUIRED', 'message': 'Пеш аз оғози кор тасдиқи ронанда лозим аст'})
        return
    payload = {key: value for key, value in data.items() if key not in {'token', 'id_token', 'driver_id'}}
    payload['driver_id'] = owner_uid
    payload['owner_uid'] = owner_uid
    socketio.emit('update_location', payload, skip_sid=request.sid)


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
if __name__ == '__main__':
    print('\n' + '='*60)
    print('  InterTaxi Flask Server Started!')
    print('  Web UI:     http://localhost:5000')
    print('  API:       http://localhost:5000/api/trips')
    print('  Socket.IO: http://localhost:5000')
    print('='*60 + '\n')

    port = int(os.environ.get("PORT", 5000))
    socketio.run(app, host='0.0.0.0', port=port, debug=False)
