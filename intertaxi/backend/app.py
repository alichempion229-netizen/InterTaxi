"""
InterTaxi backend — Flask + Flask-SocketIO + SQLAlchemy.

Endpoints / events:
  REST:
    GET    /api/health            -> {"ok": true}
    GET    /api/trips             -> {"trips": [...]} (optional ?from= &to= filter)
    POST   /api/trips             -> create a trip (201)
    DELETE /api/trips/<trip_id>   -> delete trip + broadcast `trip_deleted`

  Socket.IO:
    post_trip   -> creates trip, broadcasts `new_trip`
    get_trips   -> emits `trips_list` back to the requester
    book_trip   -> decrements seats, broadcasts `trip_updated`,
                   acks `booking_confirmed` to the booking passenger
    delete_trip -> deletes trip, broadcasts `trip_deleted` to ALL clients
"""

import os
import json
import io
import shutil
import tempfile
import unicodedata
import uuid
import warnings
import hashlib
import hmac
import logging
import secrets
from sqlalchemy.exc import IntegrityError
from datetime import datetime, timedelta, timezone
from functools import wraps

from flask import (
    Flask, g, has_request_context, jsonify, request, send_file,
    send_from_directory,
)
from flask_socketio import SocketIO, emit, join_room
from flask_sqlalchemy import SQLAlchemy
from sqlalchemy import MetaData, Table, func, inspect, or_, text
from PIL import Image, ImageOps, UnidentifiedImageError
from werkzeug.exceptions import HTTPException, InternalServerError
from storage import create_verification_storage

# ---------------------------------------------------------------------------
# App & extensions
# ---------------------------------------------------------------------------

DB_URI = os.environ.get(
    "DATABASE_URL",
    "sqlite:///" + os.path.join(os.path.dirname(os.path.abspath(__file__)), "trips.db"),
).replace("postgres://", "postgresql://", 1)

app = Flask(__name__)
basedir = os.path.abspath(os.path.dirname(__file__))
ADMIN_PANEL_ROOT = os.path.join(basedir, "admin_panel")
ADMIN_AUTH_DISABLED = os.environ.get("ADMIN_AUTH_DISABLED") == "1"
if ADMIN_AUTH_DISABLED and (
    "RENDER" in os.environ
    or os.environ.get("FLASK_ENV", "").strip().lower() == "production"
    or os.environ.get("APP_ENV", "").strip().lower() == "production"
):
    raise RuntimeError(
        "ADMIN_AUTH_DISABLED=1 is for local development only and cannot be "
        "used when RENDER or production environment settings are present."
    )
app.config["SQLALCHEMY_DATABASE_URI"] = DB_URI
app.config["SQLALCHEMY_TRACK_MODIFICATIONS"] = False
app.config["MAX_CONTENT_LENGTH"] = 25 * 1024 * 1024
UPLOAD_ROOT = os.environ.get("UPLOAD_ROOT", os.path.join(app.root_path, "uploads"))
MAX_TRIP_PHOTO_BYTES = 8 * 1024 * 1024
MAX_VERIFICATION_IMAGE_BYTES = 8 * 1024 * 1024
MAX_VERIFICATION_IMAGE_PIXELS = 40_000_000
VERIFICATION_STORAGE_ROOT = os.path.realpath(os.environ.get(
    "VERIFICATION_STORAGE_ROOT", os.path.join(basedir, "private_verifications")
))
ADMIN_SESSION_HOURS = 8

if os.path.commonpath((os.path.realpath(UPLOAD_ROOT), VERIFICATION_STORAGE_ROOT)) in {
    os.path.realpath(UPLOAD_ROOT), VERIFICATION_STORAGE_ROOT,
}:
    raise RuntimeError("Verification storage must be outside the public upload directory.")

db = SQLAlchemy(app)

socketio = SocketIO(app, cors_allowed_origins="*")
EARNINGS_TIMEZONE = timezone(timedelta(hours=5), "Asia/Dushanbe")
logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger(__name__)


def _verification_storage():
    storage_env = dict(os.environ)
    storage_env["VERIFICATION_STORAGE_ROOT"] = VERIFICATION_STORAGE_ROOT
    return create_verification_storage(storage_env)


@app.errorhandler(HTTPException)
def api_http_error(error):
    if request.path.startswith("/api/"):
        return jsonify({"ok": False, "error": error.description}), error.code
    return error


@app.errorhandler(Exception)
def api_unhandled_error(error):
    if request.path.startswith("/api/"):
        app.logger.exception("Unhandled API error for %s", request.path)
        return jsonify({"ok": False, "error": "Internal server error"}), 500
    return InternalServerError()


def _utc_iso(value):
    if value is None:
        return None
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc).isoformat()


def _public_upload_url(path):
    if not path:
        return ""
    if str(path).startswith(("http://", "https://")):
        return str(path)
    if has_request_context():
        return f"{request.url_root.rstrip('/')}/{str(path).lstrip('/')}"
    return str(path)


def _optional_trip_string(value):
    normalized = str(value or "").strip()
    return normalized or None


@app.after_request
def _allow_api_cors(response):
    response.headers.setdefault("Access-Control-Allow-Origin", "*")
    response.headers.setdefault(
        "Access-Control-Allow-Headers", "Authorization, Content-Type"
    )
    response.headers.setdefault(
        "Access-Control-Allow-Methods", "GET, POST, OPTIONS"
    )
    return response


# ---------------------------------------------------------------------------
# Model
# ---------------------------------------------------------------------------

class Trip(db.Model):
    """A driver's announced trip (эълон)."""

    __tablename__ = "trips"

    # UUID string primary key — matches the rows already stored on the
    # production database (Render), e.g. "42192e1f-788e-4312-a057-...".
    id = db.Column(
        db.String(64),
        primary_key=True,
        default=lambda: str(uuid.uuid4()),
    )
    driver_id = db.Column(db.String(64), index=True, nullable=False)
    owner_uid = db.Column(db.String(128), index=True, nullable=True)
    driver_name = db.Column(db.String(120), default="", nullable=False)
    driver_phone = db.Column(db.String(32), default="", nullable=False)
    from_location = db.Column(db.String(120), nullable=False)
    to_location = db.Column(db.String(120), nullable=False)
    price = db.Column(db.Integer, default=0, nullable=False)
    available_seats = db.Column(db.Integer, default=0, nullable=False)
    departure_time = db.Column(db.String(32), default="", nullable=False)
    duration_minutes = db.Column(db.Integer, default=0, nullable=False)
    car_brand = db.Column(db.String(80), nullable=True)
    car_model = db.Column(db.String(80), nullable=True)
    car_color = db.Column(db.String(40), nullable=True)
    car_plate = db.Column(db.String(40), nullable=True)
    car_photo_front = db.Column(db.String(512), nullable=True)
    car_photo_rear = db.Column(db.String(512), nullable=True)
    car_photo_side = db.Column(db.String(512), nullable=True)
    car_thumb_front = db.Column(db.String(512), nullable=True)
    car_thumb_rear = db.Column(db.String(512), nullable=True)
    car_thumb_side = db.Column(db.String(512), nullable=True)
    status = db.Column(db.String(16), default="active", index=True, nullable=False)
    started_at = db.Column(db.DateTime, nullable=True)
    completed_at = db.Column(db.DateTime, nullable=True)
    created_at = db.Column(
        db.DateTime,
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
    )

    def to_dict(self):
        """Serializes to the exact JSON shape the Flutter client expects."""
        photo_paths = [
            self.car_photo_front,
            self.car_photo_rear,
            self.car_photo_side,
        ]
        thumb_paths = [
            self.car_thumb_front,
            self.car_thumb_rear,
            self.car_thumb_side,
        ]
        return {
            "id": self.id,
            "driver_id": self.driver_id,
            "driver_name": self.driver_name,
            "driver_phone": self.driver_phone,
            "driver_avatar_url": UserProfile.query.filter_by(uid=self.owner_uid).with_entities(UserProfile.avatar_url).scalar() if self.owner_uid else None,
            "from_location": self.from_location,
            "to_location": self.to_location,
            "price": self.price,
            "available_seats": self.available_seats,
            "departure_time": self.departure_time,
            "duration_minutes": self.duration_minutes,
            "car_brand": self.car_brand,
            "car_model": self.car_model,
            "car_color": self.car_color,
            "car_plate": self.car_plate,
            "car_photo_front": _public_upload_url(self.car_photo_front),
            "car_photo_rear": _public_upload_url(self.car_photo_rear),
            "car_photo_side": _public_upload_url(self.car_photo_side),
            "car_thumb_front": _public_upload_url(self.car_thumb_front),
            "car_thumb_rear": _public_upload_url(self.car_thumb_rear),
            "car_thumb_side": _public_upload_url(self.car_thumb_side),
            "car_photos": [_public_upload_url(path) for path in photo_paths],
            "car_photo_thumbs": [
                _public_upload_url(path) for path in thumb_paths
            ],
            "status": self.status,
            "completed_at": _utc_iso(self.completed_at),
            "created_at": self.created_at.isoformat() if self.created_at else "",
        }


class UserProfile(db.Model):
    __tablename__ = "user_profiles"

    uid = db.Column(db.String(128), primary_key=True)
    avatar_url = db.Column(db.String(512), nullable=True)
    push_token = db.Column(db.String(512), nullable=True)

    def to_dict(self):
        return {"uid": self.uid, "avatar_url": _public_upload_url(self.avatar_url)}


class Earning(db.Model):
    """Immutable fare captured once when an owned trip is completed."""

    __tablename__ = "earnings"

    id = db.Column(db.String(64), primary_key=True, default=lambda: str(uuid.uuid4()))
    driver_id = db.Column(db.String(64), index=True, nullable=False)
    owner_uid = db.Column(db.String(128), index=True, nullable=False)
    trip_id = db.Column(db.String(64), unique=True, nullable=False)
    amount = db.Column(db.Integer, nullable=False)
    from_location = db.Column(db.String(120), default="", nullable=False)
    to_location = db.Column(db.String(120), default="", nullable=False)
    created_at = db.Column(db.DateTime, nullable=False)


class Booking(db.Model):
    """A passenger booking that must remain visible to the driver."""

    __tablename__ = "bookings"

    id = db.Column(db.String(64), primary_key=True, default=lambda: str(uuid.uuid4()))
    trip_id = db.Column(db.String(64), index=True, nullable=False)
    driver_id = db.Column(db.String(64), index=True, nullable=False)
    passenger_name = db.Column(db.String(120), default="", nullable=False)
    passenger_phone = db.Column(db.String(32), default="", nullable=False)
    passenger_uid = db.Column(db.String(128), nullable=True, index=True)
    from_location = db.Column(db.String(120), default="", nullable=False)
    to_location = db.Column(db.String(120), default="", nullable=False)
    requested_seats = db.Column(db.Integer, default=1, nullable=False)
    status = db.Column(db.String(16), default="pending", nullable=False)
    driver_message = db.Column(db.String(500), default="", nullable=False)
    created_at = db.Column(
        db.DateTime,
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
    )

    def to_dict(self):
        trip = db.session.get(Trip, self.trip_id)
        return {
            "id": self.id,
            "trip_id": self.trip_id,
            "driver_id": self.driver_id,
            "driver_phone": trip.driver_phone if trip else "",
            "passenger_name": self.passenger_name,
            "passenger_phone": self.passenger_phone,
            "passenger_avatar_url": UserProfile.query.filter_by(uid=self.passenger_uid).with_entities(UserProfile.avatar_url).scalar() if self.passenger_uid else None,
            "from_location": self.from_location,
            "to_location": self.to_location,
            "requested_seats": self.requested_seats,
            "status": self.status,
            "driver_message": self.driver_message,
            "created_at": self.created_at.isoformat() if self.created_at else "",
        }


class Review(db.Model):
    """One passenger review for one accepted booking."""

    __tablename__ = "reviews"

    id = db.Column(db.String(64), primary_key=True, default=lambda: str(uuid.uuid4()))
    trip_id = db.Column(db.String(64), index=True, nullable=False)
    booking_id = db.Column(db.String(64), unique=True, nullable=False)
    driver_id = db.Column(db.String(64), index=True, nullable=False)
    passenger_phone = db.Column(db.String(32), nullable=False)
    rating = db.Column(db.Integer, nullable=False)
    text = db.Column(db.Text, default="", nullable=False)

    def to_dict(self):
        return {
            "id": self.id,
            "trip_id": self.trip_id,
            "booking_id": self.booking_id,
            "driver_id": self.driver_id,
            "passenger_phone": self.passenger_phone,
            "rating": self.rating,
            "text": self.text,
        }


# Driver verification and admin-panel data live in the deployed database so
# review state remains available across restarts and worker instances.
class DriverVerification(db.Model):
    __tablename__ = "driver_verifications"
    __table_args__ = (
        db.UniqueConstraint(
            "driver_id", "idempotency_key", name="uq_verification_driver_idempotency"
        ),
        db.Index(
            "uq_driver_one_pending_verification", "driver_id", unique=True,
            postgresql_where=text("status = 'pending'"),
            sqlite_where=text("status = 'pending'"),
        ),
    )

    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    driver_id = db.Column(db.String(128), nullable=False, index=True)
    driver_name = db.Column(db.String(128), nullable=False, default="")
    driver_phone = db.Column(db.String(32), nullable=False, default="")
    document_type = db.Column(db.String(24), nullable=False)
    document_image_key = db.Column(db.String(255), nullable=False)
    selfie_image_key = db.Column(db.String(255), nullable=False)
    status = db.Column(db.String(16), nullable=False, default="pending", index=True)
    reject_reason = db.Column(db.String(500), nullable=True)
    reviewed_by = db.Column(db.String(128), nullable=True)
    reviewed_at = db.Column(db.DateTime(timezone=True), nullable=True)
    idempotency_key = db.Column(db.String(64), nullable=False)
    created_at = db.Column(
        db.DateTime(timezone=True), nullable=False,
        default=lambda: datetime.now(timezone.utc), index=True,
    )
    updated_at = db.Column(
        db.DateTime(timezone=True), nullable=False,
        default=lambda: datetime.now(timezone.utc),
        onupdate=lambda: datetime.now(timezone.utc),
    )

    def to_driver_dict(self):
        return {
            "id": self.id,
            "document_type": self.document_type,
            "status": self.status,
            "reject_reason": self.reject_reason,
            "created_at": self.created_at.isoformat() if self.created_at else None,
            "updated_at": self.updated_at.isoformat() if self.updated_at else None,
        }

    def to_admin_dict(self):
        return {
            **self.to_driver_dict(),
            "driver_id": self.driver_id,
            "driver_name": self.driver_name,
            "driver_phone": self.driver_phone,
            "reviewed_by": self.reviewed_by,
            "reviewed_at": self.reviewed_at.isoformat() if self.reviewed_at else None,
        }


class DriverNotification(db.Model):
    __tablename__ = "notifications"
    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    driver_id = db.Column(db.String(128), nullable=False, index=True)
    verification_id = db.Column(db.String(36), nullable=True, index=True)
    message = db.Column(db.String(500), nullable=False)
    created_at = db.Column(
        db.DateTime(timezone=True), nullable=False,
        default=lambda: datetime.now(timezone.utc), index=True,
    )
    read_at = db.Column(db.DateTime(timezone=True), nullable=True)

    def to_dict(self):
        return {
            "id": self.id,
            "verification_id": self.verification_id,
            "message": self.message,
            "created_at": self.created_at.isoformat() if self.created_at else None,
            "read_at": self.read_at.isoformat() if self.read_at else None,
        }


class VerificationSubmissionAttempt(db.Model):
    __tablename__ = "verification_submission_attempts"
    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    driver_id = db.Column(db.String(128), nullable=False, index=True)
    created_at = db.Column(
        db.DateTime(timezone=True), nullable=False,
        default=lambda: datetime.now(timezone.utc), index=True,
    )


class VerificationAuditLog(db.Model):
    __tablename__ = "audit_logs"
    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    verification_id = db.Column(db.String(36), nullable=False, index=True)
    actor_admin_id = db.Column(db.String(36), nullable=False, index=True)
    action = db.Column(db.String(16), nullable=False)
    reason = db.Column(db.String(500), nullable=True)
    created_at = db.Column(
        db.DateTime(timezone=True), nullable=False,
        default=lambda: datetime.now(timezone.utc), index=True,
    )


class AdminAccount(db.Model):
    __tablename__ = "admin_accounts"
    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    username = db.Column(db.String(120), unique=True, nullable=False)
    password_hash = db.Column(db.String(512), nullable=False)
    created_at = db.Column(
        db.DateTime(timezone=True), nullable=False,
        default=lambda: datetime.now(timezone.utc),
    )


class AdminSession(db.Model):
    __tablename__ = "admin_sessions"
    token_hash = db.Column(db.String(64), primary_key=True)
    admin_id = db.Column(db.String(36), nullable=False, index=True)
    expires_at = db.Column(db.DateTime(timezone=True), nullable=False, index=True)
    created_at = db.Column(
        db.DateTime(timezone=True), nullable=False,
        default=lambda: datetime.now(timezone.utc),
    )


class AdminLoginAttempt(db.Model):
    __tablename__ = "admin_login_attempts"
    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    fingerprint = db.Column(db.String(64), nullable=False, index=True)
    created_at = db.Column(
        db.DateTime(timezone=True), nullable=False,
        default=lambda: datetime.now(timezone.utc), index=True,
    )


with app.app_context():
    db.create_all()
    # Existing deployments may predate the driver identity fields that appear
    # in the admin review queue. Add them without replacing any B tables.
    verification_columns = {
        column["name"]
        for column in inspect(db.engine).get_columns("driver_verifications")
    }
    for column_name, definition in {
        "driver_name": "VARCHAR(128) DEFAULT '' NOT NULL",
        "driver_phone": "VARCHAR(32) DEFAULT '' NOT NULL",
    }.items():
        if column_name not in verification_columns:
            db.session.execute(
                text(
                    f"ALTER TABLE driver_verifications ADD COLUMN "
                    f"{column_name} {definition}"
                )
            )
    db.session.commit()
    if db.engine.dialect.name == "sqlite":
        existing_columns = {
            row[1] for row in db.session.execute(text("PRAGMA table_info(trips)"))
        }
    else:
        existing_columns = {
            column["name"] for column in inspect(db.engine).get_columns("trips")
        }
    new_columns = {
        "duration_minutes": "INTEGER DEFAULT 0 NOT NULL",
        "car_brand": "VARCHAR(80) NULL",
        "car_model": "VARCHAR(80) NULL",
        "car_color": "VARCHAR(40) NULL",
        "car_plate": "VARCHAR(40) NULL",
        "car_photo_front": "VARCHAR(512) NULL",
        "car_photo_rear": "VARCHAR(512) NULL",
        "car_photo_side": "VARCHAR(512) NULL",
        "car_thumb_front": "VARCHAR(512) NULL",
        "car_thumb_rear": "VARCHAR(512) NULL",
        "car_thumb_side": "VARCHAR(512) NULL",
        "completed_at": "DATETIME NULL",
        "started_at": "DATETIME NULL",
        "owner_uid": "VARCHAR(128) NULL",
    }
    for column_name, definition in new_columns.items():
        if column_name not in existing_columns:
            db.session.execute(
                text(f"ALTER TABLE trips ADD COLUMN {column_name} {definition}")
            )
    db.session.commit()
    booking_columns = {column[1] for column in db.session.execute(text("PRAGMA table_info(bookings)"))} if db.engine.dialect.name == "sqlite" else {column["name"] for column in inspect(db.engine).get_columns("bookings")}
    if "driver_message" not in booking_columns:
        db.session.execute(text("ALTER TABLE bookings ADD COLUMN driver_message VARCHAR(500) DEFAULT '' NOT NULL"))
        db.session.commit()
    if db.engine.dialect.name == "sqlite":
        trip_info = list(
            db.session.execute(text("PRAGMA table_info(trips)")).fetchall()
        )
        nullable_columns = {"car_brand", "car_model", "car_color", "car_plate"}
        if any(row[1] in nullable_columns and row[3] for row in trip_info):
            bind = db.engine
            existing_trip = Table("trips", MetaData(), autoload_with=bind)
            migration_metadata = MetaData()
            migration_name = "trips_nullable_migration"
            stale = Table(migration_name, MetaData(), autoload_with=bind) if inspect(bind).has_table(migration_name) else None
            if stale is not None:
                stale.drop(bind)
            migrated_trip = existing_trip.to_metadata(
                migration_metadata,
                name=migration_name,
            )
            for column_name in nullable_columns:
                migrated_trip.c[column_name].nullable = True
            for index in tuple(migrated_trip.indexes):
                migrated_trip.indexes.remove(index)
            migrated_trip.create(bind)
            quote = bind.dialect.identifier_preparer.quote
            copy_columns = [column.name for column in existing_trip.columns]
            quoted_columns = ", ".join(quote(name) for name in copy_columns)
            schema_objects = db.session.execute(
                text(
                    "SELECT sql FROM sqlite_master "
                    "WHERE tbl_name = 'trips' AND type IN ('index', 'trigger') "
                    "AND sql IS NOT NULL"
                )
            ).scalars().all()
            db.session.commit()
            with bind.begin() as connection:
                connection.execute(
                    text(
                        f"INSERT INTO {quote(migration_name)} ({quoted_columns}) "
                        f"SELECT {quoted_columns} FROM {quote('trips')}"
                    )
                )
                connection.execute(text("DROP TABLE trips"))
                connection.execute(
                    text(
                        f"ALTER TABLE {quote(migration_name)} "
                        f"RENAME TO {quote('trips')}"
                    )
                )
                for schema_sql in schema_objects:
                    connection.execute(text(schema_sql))
            db.metadata.create_all(bind)
    elif db.engine.dialect.name == "postgresql":
        trip_columns = {
            column["name"]: column
            for column in inspect(db.engine).get_columns("trips")
        }
        for column_name in ("car_brand", "car_model", "car_color", "car_plate"):
            if not trip_columns[column_name]["nullable"]:
                db.session.execute(
                    text(
                        f"ALTER TABLE trips ALTER COLUMN {column_name} DROP NOT NULL"
                    )
                )
    existing_booking_columns = {
        column["name"] for column in inspect(db.engine).get_columns("bookings")
    }
    booking_columns = {
        "requested_seats": "INTEGER DEFAULT 1 NOT NULL",
        "status": "VARCHAR(16) DEFAULT 'pending' NOT NULL",
        "passenger_uid": "VARCHAR(128) NULL",
    }
    for column_name, definition in booking_columns.items():
        if column_name not in existing_booking_columns:
            db.session.execute(
                text(f"ALTER TABLE bookings ADD COLUMN {column_name} {definition}")
            )
    existing_profile_columns = {
        column["name"] for column in inspect(db.engine).get_columns("user_profiles")
    }
    for column_name in ("avatar_url", "push_token"):
        if column_name not in existing_profile_columns:
            db.session.execute(
                text(f"ALTER TABLE user_profiles ADD COLUMN {column_name} VARCHAR(512) NULL")
            )
    db.session.execute(
        text("CREATE INDEX IF NOT EXISTS ix_trips_owner_uid ON trips (owner_uid)")
    )
    db.session.commit()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _broadcast_trip_deleted(trip_id) -> None:
    """Tells every connected client (drivers AND passengers) that a trip
    was removed so their lists update in real time."""
    socketio.emit("trip_deleted", {"id": str(trip_id)})


def _delete_trip_by_id(trip_id) -> bool:
    """Deletes a trip by its id. IDs are UUID strings (e.g.
    "42192e1f-788e-4312-a057-5ecc4129748a"), but any value is accepted —
    it is only used as an exact lookup key. Returns True when the trip
    existed and was removed."""
    key = str(trip_id).strip() if trip_id is not None else ""
    if not key:
        return False
    trip = db.session.get(Trip, key)
    if trip is None:
        return False
    db.session.delete(trip)
    db.session.commit()
    _broadcast_trip_deleted(key)
    return True

# ---------------------------------------------------------------------------
# REST endpoints
# ---------------------------------------------------------------------------

@app.route("/api/health", methods=["GET"])
def health():
    return jsonify({"ok": True})


def _normalize_location(value: str) -> str:
    """Normalizes route names before applying the passenger route filter."""
    return " ".join(
        unicodedata.normalize("NFC", str(value or "")).casefold().split()
    )


def _firebase_uid_for_token(token: str) -> str:
    """Verifies a Firebase ID token using server-side Admin credentials."""
    import firebase_admin
    from firebase_admin import auth, credentials

    try:
        firebase_admin.get_app()
    except ValueError:
        service_account_json = os.environ.get("FIREBASE_SERVICE_ACCOUNT_JSON", "").strip()
        if service_account_json:
            credential = credentials.Certificate(json.loads(service_account_json))
        else:
            credential = credentials.ApplicationDefault()
        firebase_admin.initialize_app(
            credential,
            {"projectId": os.environ.get("FIREBASE_PROJECT_ID", "intertaxi-5b711")},
        )

    claims = auth.verify_id_token(token, check_revoked=True)
    uid = str(claims.get("uid", "")).strip()
    if not uid:
        raise ValueError("Firebase token has no uid")
    return uid


def _firebase_uid_from_request():
    authorization = request.headers.get("Authorization", "")
    scheme, _, token = authorization.partition(" ")
    if scheme.lower() != "bearer" or not token.strip():
        return None, (jsonify({"ok": False, "error": "Authentication required"}), 401)
    try:
        return _firebase_uid_for_token(token.strip()), None
    except ImportError:
        return None, (jsonify({"ok": False, "error": "Authentication is unavailable"}), 503)
    except Exception:
        app.logger.warning("Rejected invalid Firebase ID token", exc_info=True)
        return None, (jsonify({"ok": False, "error": "Not authorized"}), 401)


def _optional_firebase_uid_from_request():
    if not request.headers.get("Authorization"):
        return None, None
    return _firebase_uid_from_request()


def send_push(user_id, title, body, data=None):
    profile = db.session.get(UserProfile, str(user_id)) if user_id else None
    if profile is None or not profile.push_token:
        return False
    try:
        import firebase_admin
        from firebase_admin import credentials, messaging

        try:
            firebase_admin.get_app()
        except ValueError:
            service_account_json = os.environ.get("FIREBASE_SERVICE_ACCOUNT_JSON", "").strip()
            credential = (
                credentials.Certificate(json.loads(service_account_json))
                if service_account_json
                else credentials.ApplicationDefault()
            )
            firebase_admin.initialize_app(
                credential,
                {"projectId": os.environ.get("FIREBASE_PROJECT_ID", "intertaxi-5b711")},
            )
        messaging.send(messaging.Message(
            token=profile.push_token,
            notification=messaging.Notification(title=title, body=body),
            data={str(key): str(value) for key, value in (data or {}).items()},
            android=messaging.AndroidConfig(
                priority="high",
                notification=messaging.AndroidNotification(channel_id="intertaxi"),
            ),
        ))
        return True
    except Exception:
        app.logger.exception("Could not send push notification to %s", user_id)
        return False


def _api_error(code, message, status):
    return {"error": {"code": code, "message": message}}, status


def _verification_status_for(driver_id):
    return DriverVerification.query.filter_by(driver_id=driver_id).order_by(
        DriverVerification.created_at.desc(), DriverVerification.id.desc()
    ).first()


def _password_hash(password, salt=None):
    salt_bytes = salt or secrets.token_bytes(16)
    result = hashlib.scrypt(
        password.encode("utf-8"), salt=salt_bytes, n=2**14, r=8, p=1, dklen=64
    )
    return f"scrypt$16384$8$1${salt_bytes.hex()}${result.hex()}"


def _password_matches(password, encoded):
    try:
        algorithm, n, r, p, salt_hex, expected_hex = encoded.split("$")
        if algorithm != "scrypt":
            return False
        actual = hashlib.scrypt(
            password.encode("utf-8"), salt=bytes.fromhex(salt_hex),
            n=int(n), r=int(r), p=int(p), dklen=64,
        )
        return hmac.compare_digest(actual.hex(), expected_hex)
    except (ValueError, TypeError):
        return False


def _is_loopback_admin_request():
    return request.remote_addr in {"127.0.0.1", "::1"}


def _dev_admin_account():
    account = AdminAccount.query.order_by(
        AdminAccount.created_at.asc(), AdminAccount.id.asc()
    ).first()
    if account is None:
        account = AdminAccount(
            username="dev-admin", password_hash=_password_hash(secrets.token_urlsafe(48))
        )
        db.session.add(account)
        db.session.commit()
    return account


def _admin_from_request():
    if ADMIN_AUTH_DISABLED and _is_loopback_admin_request():
        return _dev_admin_account()
    scheme, _, token = request.headers.get("Authorization", "").partition(" ")
    if scheme.lower() != "bearer" or not token.strip():
        return None
    token_hash = hashlib.sha256(token.strip().encode("utf-8")).hexdigest()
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
    return db.session.get(AdminAccount, session.admin_id)


def require_admin(function):
    @wraps(function)
    def wrapped(*args, **kwargs):
        admin = _admin_from_request()
        if admin is None:
            return _api_error(
                "ADMIN_AUTH_REQUIRED", "Administrator authentication required.", 401
            )
        g.admin_account = admin
        return function(*args, **kwargs)

    return wrapped


def _save_private_verification_image(upload):
    raw = upload.stream.read(MAX_VERIFICATION_IMAGE_BYTES + 1)
    if not raw:
        raise ValueError("Image is empty.")
    if len(raw) > MAX_VERIFICATION_IMAGE_BYTES:
        raise OverflowError("Each image must be 8 MB or smaller.")
    if raw.startswith(b"\xff\xd8\xff"):
        expected_format = "JPEG"
    elif raw.startswith(b"\x89PNG\r\n\x1a\n"):
        expected_format = "PNG"
    elif len(raw) >= 12 and raw[:4] == b"RIFF" and raw[8:12] == b"WEBP":
        expected_format = "WEBP"
    else:
        raise ValueError("Image must be a real JPEG, PNG, or WebP file.")
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(io.BytesIO(raw)) as probe:
                if probe.format != expected_format:
                    raise ValueError("Image bytes do not match the image format.")
                if (
                    probe.width > 12000
                    or probe.height > 12000
                    or probe.width * probe.height > MAX_VERIFICATION_IMAGE_PIXELS
                ):
                    raise ValueError("Image dimensions are too large.")
                probe.verify()
            with Image.open(io.BytesIO(raw)) as source:
                source.load()
                output = io.BytesIO()
                ImageOps.exif_transpose(source).convert("RGB").save(
                    output, format="JPEG", quality=90, optimize=True
                )
    except (
        Image.DecompressionBombError, Image.DecompressionBombWarning,
        OSError, UnidentifiedImageError,
    ) as error:
        raise ValueError("Image is corrupt or unsupported.") from error
    key = f"{uuid.uuid4().hex}.jpg"
    _verification_storage().put(key, output.getvalue())
    return key


def _delete_verification_image(key):
    try:
        _verification_storage().delete(key)
    except Exception:
        logger.warning("Could not clean up a verification image object.")


@app.route("/")
def home():
    return {"status": "online", "message": "InterTaxi Backend is running!"}, 200


@app.route("/admin")
@app.route("/admin/")
def admin_panel_index():
    return send_from_directory(ADMIN_PANEL_ROOT, "index.html")


@app.route("/admin/<path:filename>")
def admin_panel_asset(filename):
    return send_from_directory(ADMIN_PANEL_ROOT, filename)


@app.route("/api/admin/auth-mode", methods=["GET"])
def admin_auth_mode():
    return {"auth_disabled": bool(ADMIN_AUTH_DISABLED and _is_loopback_admin_request())}, 200


@app.route("/api/driver/verifications", methods=["POST"])
def submit_driver_verification():
    driver_id, auth_error = _firebase_uid_from_request()
    if auth_error:
        return _api_error("AUTH_REQUIRED", "A valid driver token is required.", 401)
    storage_backend = os.environ.get("VERIFICATION_STORAGE_BACKEND", "local").strip().lower()
    if storage_backend != "s3" and (
        os.environ.get("APP_ENV", "").lower() == "production" or os.environ.get("RENDER")
    ):
        return _api_error("STORAGE_NOT_CONFIGURED", "Production verification storage is not configured.", 503)
    try:
        _verification_storage()
    except Exception:
        return _api_error("STORAGE_NOT_CONFIGURED", "Verification object storage is not configured.", 503)
    idempotency_key = request.form.get("idempotency_key", "").strip()
    document_type = request.form.get("document_type", "").strip().lower()
    driver_name = request.form.get("driver_name", "").strip()
    driver_phone = request.form.get("driver_phone", "").strip()
    if len(driver_name) > 128 or len(driver_phone) > 32:
        return _api_error("INVALID_DRIVER_PROFILE", "Driver name or phone is too long.", 400)
    if not idempotency_key or len(idempotency_key) > 64:
        return _api_error("INVALID_IDEMPOTENCY_KEY", "A valid idempotency key is required.", 400)
    cutoff = datetime.now(timezone.utc) - timedelta(minutes=10)
    VerificationSubmissionAttempt.query.filter(
        VerificationSubmissionAttempt.created_at
        < datetime.now(timezone.utc) - timedelta(hours=24)
    ).delete(synchronize_session=False)
    recent_count = VerificationSubmissionAttempt.query.filter(
        VerificationSubmissionAttempt.driver_id == driver_id,
        VerificationSubmissionAttempt.created_at >= cutoff,
    ).count()
    if recent_count >= 5:
        db.session.commit()
        return _api_error("RATE_LIMITED", "Too many submissions. Try again later.", 429)
    db.session.add(VerificationSubmissionAttempt(driver_id=driver_id))
    db.session.commit()
    existing = DriverVerification.query.filter_by(
        driver_id=driver_id, idempotency_key=idempotency_key
    ).first()
    if existing is not None:
        return {"verification": existing.to_driver_dict(), "duplicate": True}, 200
    if document_type not in {"passport", "driving_license"}:
        return _api_error("INVALID_DOCUMENT_TYPE", "Document type must be passport or driving_license.", 400)
    latest = _verification_status_for(driver_id)
    if latest is not None and latest.status == "approved":
        return _api_error("ALREADY_APPROVED", "This driver is already approved.", 409)
    if latest is not None and latest.status == "pending":
        return _api_error("VERIFICATION_PENDING", "A verification is already pending.", 409)
    document = request.files.get("document_image")
    selfie = request.files.get("selfie_image")
    if document is None or selfie is None:
        return _api_error("IMAGES_REQUIRED", "Document and selfie images are required.", 400)
    stored_keys = []
    try:
        document_key = _save_private_verification_image(document)
        stored_keys.append(document_key)
        selfie_key = _save_private_verification_image(selfie)
        stored_keys.append(selfie_key)
        verification = DriverVerification(
            driver_id=driver_id, driver_name=driver_name, driver_phone=driver_phone,
            document_type=document_type, document_image_key=document_key,
            selfie_image_key=selfie_key, status="pending", idempotency_key=idempotency_key,
        )
        db.session.add(verification)
        db.session.commit()
    except OverflowError as error:
        db.session.rollback()
        for key in stored_keys:
            _delete_verification_image(key)
        return _api_error("IMAGE_TOO_LARGE", str(error), 413)
    except ValueError as error:
        db.session.rollback()
        for key in stored_keys:
            _delete_verification_image(key)
        return _api_error("INVALID_IMAGE", str(error), 400)
    except IntegrityError:
        db.session.rollback()
        for key in stored_keys:
            _delete_verification_image(key)
        existing = DriverVerification.query.filter_by(
            driver_id=driver_id, idempotency_key=idempotency_key
        ).first()
        if existing is not None:
            return {"verification": existing.to_driver_dict(), "duplicate": True}, 200
        return _api_error("SUBMISSION_FAILED", "Could not submit verification.", 500)
    except Exception:
        db.session.rollback()
        for key in stored_keys:
            _delete_verification_image(key)
        logger.exception("Driver verification submission failed.")
        return _api_error("SUBMISSION_FAILED", "Could not submit verification.", 500)
    return {"verification": verification.to_driver_dict(), "duplicate": False}, 201


@app.route("/api/driver/verification", methods=["GET"])
def get_my_driver_verification():
    driver_id, auth_error = _firebase_uid_from_request()
    if auth_error:
        return _api_error("AUTH_REQUIRED", "A valid driver token is required.", 401)
    verification = _verification_status_for(driver_id)
    return {"verification": verification.to_driver_dict() if verification else None}, 200


@app.route("/api/driver/notifications", methods=["GET"])
def get_my_driver_notifications():
    driver_id, auth_error = _firebase_uid_from_request()
    if auth_error:
        return _api_error("AUTH_REQUIRED", "A valid driver token is required.", 401)
    notifications = DriverNotification.query.filter_by(driver_id=driver_id).order_by(
        DriverNotification.created_at.desc()
    ).limit(100).all()
    return {"notifications": [item.to_dict() for item in notifications]}, 200


@app.route("/api/admin/login", methods=["POST"])
def admin_login():
    data = request.get_json(silent=True) or {}
    username = str(data.get("username", "")).strip()
    password = str(data.get("password", ""))
    if len(username) > 120 or len(password) > 1024:
        return _api_error("INVALID_CREDENTIALS", "Invalid username or password.", 401)
    now = datetime.now(timezone.utc)
    fingerprint = hashlib.sha256(
        f"{request.remote_addr or ''}\0{username.casefold()}".encode("utf-8")
    ).hexdigest()
    AdminLoginAttempt.query.filter(
        AdminLoginAttempt.created_at < now - timedelta(days=2)
    ).delete(synchronize_session=False)
    attempts = AdminLoginAttempt.query.filter(
        AdminLoginAttempt.fingerprint == fingerprint,
        AdminLoginAttempt.created_at >= now - timedelta(minutes=15),
    ).count()
    if attempts >= 10:
        db.session.commit()
        return _api_error("RATE_LIMITED", "Too many login attempts. Try again in 15 minutes.", 429)
    account = AdminAccount.query.filter_by(username=username).first()
    if account is None or not _password_matches(password, account.password_hash):
        db.session.add(AdminLoginAttempt(fingerprint=fingerprint, created_at=now))
        db.session.commit()
        return _api_error("INVALID_CREDENTIALS", "Invalid username or password.", 401)
    token = secrets.token_urlsafe(32)
    expires_at = datetime.now(timezone.utc) + timedelta(hours=ADMIN_SESSION_HOURS)
    db.session.add(AdminSession(
        token_hash=hashlib.sha256(token.encode("utf-8")).hexdigest(),
        admin_id=account.id, expires_at=expires_at,
    ))
    db.session.commit()
    return {"access_token": token, "token_type": "Bearer", "expires_at": expires_at.isoformat()}, 200


@app.route("/api/admin/verifications", methods=["GET"])
@require_admin
def list_admin_verifications():
    status = request.args.get("status", "").strip().lower()
    search = request.args.get("search", "").strip()
    try:
        page = max(1, int(request.args.get("page", "1")))
        per_page = min(100, max(1, int(request.args.get("per_page", "25"))))
    except ValueError:
        return _api_error("INVALID_PAGINATION", "Page and per_page must be integers.", 400)
    query = DriverVerification.query
    if status:
        if status not in {"pending", "approved", "rejected"}:
            return _api_error("INVALID_STATUS", "Unknown verification status.", 400)
        query = query.filter_by(status=status)
    if search:
        query = query.filter(DriverVerification.driver_id.ilike(f"%{search[:128]}%"))
    total = query.count()
    items = query.order_by(DriverVerification.created_at.desc()).offset(
        (page - 1) * per_page
    ).limit(per_page).all()
    return {
        "items": [{
            **item.to_admin_dict(),
            "document_image_url": f"/api/admin/verifications/{item.id}/images/document",
            "selfie_image_url": f"/api/admin/verifications/{item.id}/images/selfie",
        } for item in items],
        "page": page, "per_page": per_page, "total": total,
        "pages": (total + per_page - 1) // per_page,
        "counts": {value: DriverVerification.query.filter_by(status=value).count()
                   for value in ("pending", "approved", "rejected")},
    }, 200


@app.route("/api/admin/verifications/<verification_id>", methods=["GET"])
@require_admin
def get_admin_verification(verification_id):
    verification = db.session.get(DriverVerification, verification_id)
    if verification is None:
        return _api_error("NOT_FOUND", "Verification not found.", 404)
    return {"verification": {
        **verification.to_admin_dict(),
        "document_image_url": f"/api/admin/verifications/{verification.id}/images/document",
        "selfie_image_url": f"/api/admin/verifications/{verification.id}/images/selfie",
    }}, 200


@app.route("/api/admin/verifications/<verification_id>/images/<kind>", methods=["GET"])
@require_admin
def get_admin_verification_image(verification_id, kind):
    verification = db.session.get(DriverVerification, verification_id)
    if verification is None:
        return _api_error("NOT_FOUND", "Verification not found.", 404)
    key = {"document": verification.document_image_key, "selfie": verification.selfie_image_key}.get(kind)
    if not key or os.path.basename(key) != key:
        return _api_error("NOT_FOUND", "Image not found.", 404)
    try:
        image = _verification_storage().get(key)
    except FileNotFoundError:
        return _api_error("NOT_FOUND", "Image not found.", 404)
    except Exception:
        logger.warning("Could not read a private verification image.")
        return _api_error("STORAGE_UNAVAILABLE", "Image storage is unavailable.", 503)
    response = send_file(io.BytesIO(image), mimetype="image/jpeg", conditional=False, max_age=0)
    response.headers["Cache-Control"] = "no-store, private"
    response.headers["X-Content-Type-Options"] = "nosniff"
    return response


def _review_verification(verification_id, decision, reason=""):
    verification = db.session.get(DriverVerification, verification_id)
    if verification is None:
        return _api_error("NOT_FOUND", "Verification not found.", 404)
    if verification.status != "pending":
        return _api_error("ALREADY_REVIEWED", "Verification has already been reviewed.", 409)
    if decision == "rejected" and not 3 <= len(reason) <= 500:
        return _api_error("INVALID_REASON", "Rejection reason must contain 3 to 500 characters.", 400)
    now = datetime.now(timezone.utc)
    verification.status = decision
    verification.reject_reason = reason if decision == "rejected" else None
    verification.reviewed_by = g.admin_account.id
    verification.reviewed_at = now
    verification.updated_at = now
    db.session.add(VerificationAuditLog(
        verification_id=verification.id, actor_admin_id=g.admin_account.id,
        action=decision, reason=verification.reject_reason,
    ))
    db.session.add(DriverNotification(
        driver_id=verification.driver_id, verification_id=verification.id,
        message="Verification approved." if decision == "approved" else reason,
    ))
    try:
        db.session.commit()
    except Exception:
        db.session.rollback()
        logger.warning("Verification review transaction failed.")
        return _api_error("REVIEW_FAILED", "Could not save verification review.", 500)
    notification_title = "Verification approved" if decision == "approved" else "Verification rejected"
    send_push(
        verification.driver_id,
        notification_title,
        "Your driver verification was approved." if decision == "approved" else reason,
        data={"type": "driver_verification", "status": decision},
    )
    return {"verification": verification.to_admin_dict()}, 200


@app.route("/api/admin/verifications/<verification_id>/approve", methods=["POST"])
@require_admin
def approve_admin_verification(verification_id):
    return _review_verification(verification_id, "approved")


@app.route("/api/admin/verifications/<verification_id>/reject", methods=["POST"])
@require_admin
def reject_admin_verification(verification_id):
    return _review_verification(
        verification_id, "rejected", str((request.get_json(silent=True) or {}).get("reason", "")).strip()
    )


def _filter_trips_by_route(trips, from_loc: str, to_loc: str):
    normalized_from = _normalize_location(from_loc)
    normalized_to = _normalize_location(to_loc)
    return [
        trip
        for trip in trips
        if (not normalized_from
            or _normalize_location(trip.from_location) == normalized_from)
        and (not normalized_to
             or _normalize_location(trip.to_location) == normalized_to)
    ]


@app.route("/api/trips", methods=["GET"])
def get_trips():
    """Lists active trips, optionally filtered by the EXACT route.

    `?from=Кулоб&to=Душанбе` returns ONLY trips whose `from_location` and
    `to_location` equal the requested values, so the passenger main screen
    never shows trips created for another route. Only `active` trips are
    returned — deleted rows are gone from the DB and booked ones are hidden,
    therefore a deleted trip can never reappear on refresh.
    """
    query = Trip.query.filter(Trip.status == "active")
    from_loc = request.args.get("from", "").strip()
    to_loc = request.args.get("to", "").strip()
    # STRICT route filtering with `ilike` (case-insensitive exact match):
    # a passenger searching "Кулоб -> Восе" gets ONLY trips whose
    # from_location AND to_location match — never trips for another route.
    trips = _filter_trips_by_route(
        query.order_by(Trip.created_at.desc()).all(), from_loc, to_loc
    )
    return jsonify({"trips": [t.to_dict() for t in trips]})


@app.route("/api/earnings", methods=["GET"])
@app.route("/api/drivers/<string:driver_id>/earnings", methods=["GET"])
def get_driver_earnings(driver_id=None):
    """Returns only earnings owned by the authenticated Firebase user."""
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error

    period = request.args.get("period", "all").strip().lower()
    now = datetime.now(timezone.utc).astimezone(EARNINGS_TIMEZONE)
    start = None
    end = None
    if period == "day":
        start = now.replace(hour=0, minute=0, second=0, microsecond=0)
        end = start + timedelta(days=1)
    elif period == "week":
        today = now.replace(hour=0, minute=0, second=0, microsecond=0)
        start = today - timedelta(days=today.weekday())
        end = start + timedelta(days=7)
    elif period == "month":
        start = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
        end = (
            start.replace(year=start.year + 1, month=1)
            if start.month == 12
            else start.replace(month=start.month + 1)
        )
    elif period == "year":
        start = now.replace(month=1, day=1, hour=0, minute=0, second=0, microsecond=0)
        end = start.replace(year=start.year + 1)
    elif period != "all":
        return jsonify({"ok": False, "error": "Invalid earnings period"}), 400

    query = Earning.query.filter_by(owner_uid=owner_uid)
    if start is not None:
        start_utc = start.astimezone(timezone.utc).replace(tzinfo=None)
        end_utc = end.astimezone(timezone.utc).replace(tzinfo=None)
        query = query.filter(Earning.created_at >= start_utc)
        query = query.filter(Earning.created_at < end_utc)
    earnings = query.order_by(Earning.created_at.desc()).all()
    rows = []
    for earning in earnings:
        seats = db.session.query(
            func.coalesce(func.sum(Booking.requested_seats), 0),
        ).filter_by(trip_id=earning.trip_id, status="approved").scalar()
        rows.append({
            "id": earning.id,
            "trip_id": earning.trip_id,
            "from_location": earning.from_location,
            "to_location": earning.to_location,
            "seats": int(seats or 0),
            "earnings": earning.amount,
            "amount": earning.amount,
            "completed_at": _utc_iso(earning.created_at),
            "created_at": _utc_iso(earning.created_at),
        })
    return jsonify({"total": sum(row["amount"] for row in rows), "trips": rows})


@app.route("/api/trips/<string:trip_id>/start", methods=["POST"])
def start_trip_rest(trip_id: str):
    owner_uid, error = _firebase_uid_from_request()
    if error:
        app.logger.warning(
            "Trip start rejected before ownership check: trip_id=%s status=%s",
            trip_id,
            error[1] if isinstance(error, tuple) and len(error) > 1 else "unknown",
        )
        return error
    app.logger.info("Trip start ownership check: token_uid=%s trip_id=%s", owner_uid, trip_id)
    trip = Trip.query.filter_by(id=trip_id).with_for_update().first()
    if trip is None:
        app.logger.warning("Trip start failed: trip not found trip_id=%s", trip_id)
        return jsonify({"ok": False, "error": "Trip not found"}), 404
    app.logger.info(
        "Trip start trip record: trip_id=%s driver_id=%s owner_uid=%s status=%s",
        trip_id, trip.driver_id, trip.owner_uid, trip.status,
    )
    if trip.owner_uid != owner_uid:
        app.logger.warning(
            "Trip start forbidden: trip_id=%s token_uid=%s trip_owner_uid=%s",
            trip_id,
            owner_uid,
            trip.owner_uid,
        )
        return jsonify({"ok": False, "error": "Not authorized"}), 403
    if trip.status not in {"active", "booked"}:
        app.logger.warning(
            "Trip start conflict: trip_id=%s status=%s", trip_id, trip.status
        )
        return jsonify({"ok": False, "error": "Trip cannot be started"}), 409
    if trip.started_at is None:
        trip.started_at = datetime.now(timezone.utc)
        db.session.commit()
    app.logger.info("Trip started: trip_id=%s owner_uid=%s", trip_id, owner_uid)
    return jsonify({"ok": True, "trip_id": trip.id, "started_at": _utc_iso(trip.started_at)})


def _complete_trip_for_owner(trip_id: str, owner_uid: str):
    trip = Trip.query.filter_by(id=trip_id).with_for_update().first()
    if trip is None:
        return None, False, (jsonify({"ok": False, "error": "Trip not found"}), 404)
    if trip.owner_uid != owner_uid:
        return None, False, (jsonify({"ok": False, "error": "Not authorized"}), 403)

    existing = Earning.query.filter_by(trip_id=trip.id).first()
    if trip.status == "completed":
        if existing is None:
            return None, False, (jsonify({"ok": False, "error": "Completion record is missing"}), 409)
        return trip, False, None
    if trip.started_at is None:
        return None, False, (jsonify({"ok": False, "error": "Trip has not been started"}), 409)

    approved_seats = db.session.query(
        func.coalesce(func.sum(Booking.requested_seats), 0),
    ).filter_by(trip_id=trip.id, status="approved").scalar()
    amount = max(int(trip.price or 0), 0) * int(approved_seats or 0)
    completed_at = datetime.now(timezone.utc)
    trip.status = "completed"
    trip.completed_at = completed_at
    db.session.add(Earning(
        driver_id=trip.driver_id,
        owner_uid=owner_uid,
        trip_id=trip.id,
        amount=amount,
        from_location=trip.from_location,
        to_location=trip.to_location,
        created_at=completed_at,
    ))
    try:
        db.session.commit()
    except IntegrityError:
        db.session.rollback()
        trip = db.session.get(Trip, trip_id)
        existing = Earning.query.filter_by(trip_id=trip_id).first()
        if trip is not None and trip.owner_uid == owner_uid and existing is not None:
            return trip, False, None
        return None, False, (jsonify({"ok": False, "error": "Trip completion conflict"}), 409)
    return trip, True, None


def _emit_trip_completed(trip):
    bookings = Booking.query.filter_by(trip_id=trip.id, status="approved").all()
    for booking in bookings:
        socketio.emit(
            "trip_completed",
            {
                "trip_id": trip.id,
                "booking_id": booking.id,
                "driver_id": trip.driver_id,
                "driver_name": trip.driver_name,
                "completed_at": _utc_iso(trip.completed_at),
            },
            room=f"passenger:{booking.passenger_phone}",
        )
        send_push(
            booking.passenger_uid,
            "\u0421\u0430\u0444\u0430\u0440 \u0430\u043d\u04b7\u043e\u043c \u0448\u0443\u0434",
            "\u041b\u0443\u0442\u0444\u0430\u043d, \u0440\u043e\u043d\u0430\u043d\u0434\u0430\u0440\u043e \u0431\u0430\u04b3\u043e \u0434\u0438\u04b3\u0435\u0434",
            {"type": "trip_completed", "booking_id": booking.id, "trip_id": trip.id},
        )
    socketio.emit(
        "trip_completed",
        {
            "trip_id": trip.id,
            "driver_id": trip.driver_id,
            "completed_at": _utc_iso(trip.completed_at),
        },
        room=f"driver:{trip.driver_id}",
    )


@app.route("/api/trips/<string:trip_id>/complete", methods=["POST"])
def complete_trip_rest(trip_id: str):
    """Reliably complete a trip over REST when the driver's socket is offline."""
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    trip, created, error = _complete_trip_for_owner(trip_id, owner_uid)
    if error:
        return error
    if created:
        _emit_trip_completed(trip)
    return jsonify({"ok": True, "trip_id": trip.id})


@app.route("/api/trips", methods=["POST"])
def create_trip():
    payload = request.get_json(silent=True) or {}
    # A trip must have a verified owner so only its publishing driver can
    # later start, complete, decide bookings for, or cancel it.
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    required = ("driver_id", "from_location", "to_location")
    if any(not str(payload.get(field, "")).strip() for field in required):
        return jsonify({"ok": False, "error": "Missing required fields"}), 400

    trip = Trip(
        driver_id=str(payload["driver_id"]),
        owner_uid=owner_uid,
        driver_name=str(payload.get("driver_name", "")),
        driver_phone=str(payload.get("driver_phone", "")),
        from_location=str(payload["from_location"]),
        to_location=str(payload["to_location"]),
        price=int(payload.get("price") or 0),
        available_seats=int(payload.get("available_seats") or 0),
        departure_time=str(payload.get("departure_time", "")),
        duration_minutes=int(payload.get("duration_minutes") or 0),
        car_brand=_optional_trip_string(payload.get("car_brand")),
        car_model=_optional_trip_string(payload.get("car_model")),
        car_color=_optional_trip_string(payload.get("car_color")),
        car_plate=_optional_trip_string(payload.get("car_plate")),
        status="active",
    )
    db.session.add(trip)
    db.session.commit()
    socketio.emit("new_trip", trip.to_dict())
    return jsonify({"ok": True, "trip": trip.to_dict()}), 201


@app.route("/api/trips/<string:trip_id>/photos", methods=["POST"])
def upload_trip_photos(trip_id: str):
    owner_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    trip = db.session.get(Trip, trip_id)
    if trip is None:
        return jsonify({"ok": False, "error": "Trip not found"}), 404
    if trip.owner_uid != owner_uid:
        return jsonify({"ok": False, "error": "Not authorized"}), 403

    labels = ("front", "rear", "side")
    uploads = {label: request.files.get(label) for label in labels}
    if any(upload is None for upload in uploads.values()):
        return jsonify({"ok": False, "error": "All three photos are required"}), 400

    safe_trip_id = trip.id.replace("/", "_").replace("\\", "_")
    trip_directory = os.path.join(UPLOAD_ROOT, f"trip_{safe_trip_id}")
    os.makedirs(UPLOAD_ROOT, exist_ok=True)
    staging_directory = tempfile.mkdtemp(
        prefix=f".trip_{safe_trip_id}_", dir=UPLOAD_ROOT
    )
    timestamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    generated_paths = {}

    try:
        for label, upload in uploads.items():
            image_bytes = upload.stream.read(MAX_TRIP_PHOTO_BYTES + 1)
            if len(image_bytes) > MAX_TRIP_PHOTO_BYTES:
                return jsonify({"ok": False, "error": "Each photo must be 8 MB or smaller"}), 413
            try:
                with warnings.catch_warnings():
                    warnings.simplefilter("error", Image.DecompressionBombWarning)
                    image = Image.open(io.BytesIO(image_bytes))
                    if image.format not in {"JPEG", "PNG", "WEBP"}:
                        return jsonify({"ok": False, "error": "Photos must be JPG, PNG, or WebP images"}), 400
                    image.load()
                    image = ImageOps.exif_transpose(image).convert("RGB")
                image.thumbnail((1280, 1280), Image.Resampling.LANCZOS)
                full_name = f"{label}_{timestamp}.webp"
                thumb_name = f"{label}_{timestamp}_thumb.webp"
                image.save(
                    os.path.join(staging_directory, full_name),
                    format="WEBP",
                    quality=80,
                    method=6,
                )
                thumbnail = image.copy()
                thumbnail.thumbnail((360, 360), Image.Resampling.LANCZOS)
                thumbnail.save(
                    os.path.join(staging_directory, thumb_name),
                    format="WEBP",
                    quality=70,
                    method=6,
                )
                generated_paths[label] = (
                    f"/uploads/trip_{safe_trip_id}/{full_name}",
                    f"/uploads/trip_{safe_trip_id}/{thumb_name}",
                )
            except (Image.DecompressionBombError, Image.DecompressionBombWarning,
                    OSError, UnidentifiedImageError, ValueError):
                return jsonify({"ok": False, "error": "A photo is not a valid supported image"}), 400

        shutil.rmtree(trip_directory, ignore_errors=True)
        os.replace(staging_directory, trip_directory)
        trip.car_photo_front, trip.car_thumb_front = generated_paths["front"]
        trip.car_photo_rear, trip.car_thumb_rear = generated_paths["rear"]
        trip.car_photo_side, trip.car_thumb_side = generated_paths["side"]
        db.session.commit()
        updated_trip = trip.to_dict()
        socketio.emit("trip_updated", updated_trip)
        return jsonify({"ok": True, "trip": updated_trip})
    except Exception:
        db.session.rollback()
        app.logger.exception("Trip photo upload failed for trip %s", trip_id)
        return jsonify({"ok": False, "error": "Photo upload failed"}), 500
    finally:
        if os.path.isdir(staging_directory):
            shutil.rmtree(staging_directory, ignore_errors=True)


@app.route("/api/users/<string:user_id>", methods=["GET"])
def get_user_profile(user_id: str):
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    if owner_uid != user_id:
        return jsonify({"ok": False, "error": "Not authorized"}), 403
    profile = db.session.get(UserProfile, user_id)
    user = profile.to_dict() if profile else {"uid": user_id, "avatar_url": None}
    return jsonify({"user": user})


@app.route("/api/users/<string:user_id>/avatar", methods=["POST"])
def upload_user_avatar(user_id: str):
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    if owner_uid != user_id:
        return jsonify({"ok": False, "error": "Not authorized"}), 403
    uploaded = request.files.get("file")
    if uploaded is None:
        return jsonify({"ok": False, "error": "Image file is required"}), 400
    try:
        image = Image.open(uploaded.stream)
        image = ImageOps.exif_transpose(image).convert("RGB")
        image.thumbnail((512, 512), Image.Resampling.LANCZOS)
        directory = os.path.join(UPLOAD_ROOT, "avatars")
        os.makedirs(directory, exist_ok=True)
        filename = f"{user_id}_{int(datetime.now(timezone.utc).timestamp() * 1000)}.webp"
        image.save(os.path.join(directory, filename), "WEBP", quality=80)
    except (Image.DecompressionBombError, OSError, UnidentifiedImageError, ValueError):
        return jsonify({"ok": False, "error": "Invalid image"}), 400
    avatar_url = f"/uploads/avatars/{filename}"
    profile = db.session.get(UserProfile, user_id) or UserProfile(uid=user_id)
    profile.avatar_url = avatar_url
    db.session.add(profile)
    db.session.commit()
    return jsonify({"ok": True, "avatar_url": _public_upload_url(avatar_url)})


@app.route("/api/users/<string:user_id>/push-token", methods=["POST"])
def save_push_token(user_id: str):
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    if owner_uid != user_id:
        return jsonify({"ok": False, "error": "Not authorized"}), 403
    token = str((request.get_json(silent=True) or {}).get("token", "")).strip()
    if not token:
        return jsonify({"ok": False, "error": "Push token is required"}), 400
    profile = db.session.get(UserProfile, user_id) or UserProfile(uid=user_id)
    profile.push_token = token
    db.session.add(profile)
    db.session.commit()
    return jsonify({"ok": True})


@app.route("/uploads/<path:filename>", methods=["GET"])
def uploaded_trip_photo(filename):
    response = send_from_directory(
        UPLOAD_ROOT,
        filename,
        mimetype="image/webp",
        max_age=31536000,
        conditional=True,
    )
    response.headers["Cache-Control"] = "public, max-age=31536000, immutable"
    return response


@app.route("/api/trips/<string:trip_id>", methods=["DELETE"])
def delete_trip_rest(trip_id: str):
    """Deletes the trip PERMANENTLY from the server database and broadcasts
    `trip_deleted` to ALL connected clients.

    Flow: `_delete_trip_by_id` runs `db.session.delete(trip)` +
    `db.session.commit()`, then `socketio.emit('trip_deleted', {'id': ...})`
    fires to every passenger/driver so the trip instantly disappears from
    all client lists and never reappears on refresh.
    """
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    trip = db.session.get(Trip, trip_id)
    if trip is None:
        return jsonify({"ok": False, "error": "Trip not found"}), 404
    if trip.owner_uid != owner_uid:
        return jsonify({"ok": False, "error": "Not authorized"}), 403
    deleted = _delete_trip_by_id(trip_id)
    if not deleted:
        return jsonify({"ok": False, "error": "Trip not found"}), 404
    return jsonify({"ok": True, "id": trip_id})


@app.route("/api/bookings", methods=["GET"])
def get_bookings():
    """Returns durable bookings for a driver or passenger."""
    driver_id = request.args.get("driver_id", "").strip()
    passenger_phone = request.args.get("passenger_phone", "").strip()
    if not driver_id and not passenger_phone:
        return jsonify({"bookings": []})
    query = Booking.query
    if driver_id:
        query = query.outerjoin(Trip, Booking.trip_id == Trip.id).filter(
            or_(Booking.driver_id == driver_id, Trip.driver_phone == driver_id)
        )
    if passenger_phone:
        query = query.filter_by(passenger_phone=passenger_phone)
    bookings = query.order_by(Booking.created_at.desc()).all()
    if driver_id:
        wanted = ''.join(ch for ch in driver_id if ch.isdigit())
        if wanted:
            bookings = [
                booking for booking in Booking.query.order_by(Booking.created_at.desc()).all()
                if ''.join(ch for ch in (booking.driver_id or '') if ch.isdigit()) == wanted
                or (db.session.get(Trip, booking.trip_id) is not None and ''.join(ch for ch in (db.session.get(Trip, booking.trip_id).driver_phone or '') if ch.isdigit()) == wanted)
            ]
    trip_ids = {booking.trip_id for booking in bookings}
    trip_statuses = dict(
        db.session.query(Trip.id, Trip.status).filter(Trip.id.in_(trip_ids)).all()
    ) if trip_ids else {}
    booking_ids = {booking.id for booking in bookings}
    reviewed_booking_ids = {
        booking_id
        for (booking_id,) in db.session.query(Review.booking_id)
        .filter(Review.booking_id.in_(booking_ids))
        .all()
    } if booking_ids else set()
    result = []
    for booking in bookings:
        data = booking.to_dict()
        data["trip_status"] = trip_statuses.get(booking.trip_id)
        data["review_submitted"] = booking.id in reviewed_booking_ids
        result.append(data)
    return jsonify({"bookings": result})


@app.route("/api/bookings", methods=["DELETE"])
def delete_bookings():
    """Deletes only bookings owned by the authenticated passenger or driver."""
    user_uid, auth_error = _firebase_uid_from_request()
    if auth_error:
        return auth_error
    driver_id = request.args.get("driver_id", "").strip()
    passenger_phone = request.args.get("passenger_phone", "").strip()
    if bool(driver_id) == bool(passenger_phone):
        return jsonify({"ok": False, "error": "Select one booking owner"}), 400
    if driver_id:
        bookings = (
            Booking.query.join(Trip, Booking.trip_id == Trip.id)
            .filter(Trip.owner_uid == user_uid, Trip.driver_id == driver_id)
            .all()
        )
    if passenger_phone:
        bookings = Booking.query.filter_by(
            passenger_uid=user_uid,
            passenger_phone=passenger_phone,
        ).all()
    deleted_count = len(bookings)
    for booking in bookings:
        db.session.delete(booking)
    db.session.commit()
    return jsonify({"ok": True, "deleted": deleted_count})


def _create_booking(payload, passenger_uid=None):
    """Books one seat, stores the booking, and notifies connected clients."""
    trip_key = str(payload.get("trip_id", "") or "").strip()
    trip = db.session.get(Trip, trip_key) if trip_key else None
    if trip is None:
        return None, ("Trip not found", 404)
    try:
        requested_seats = int(payload.get("requested_seats", 1))
    except (TypeError, ValueError):
        return None, ("Invalid seat count", 400)
    if requested_seats < 1:
        return None, ("Invalid seat count", 400)
    if trip.status != "active" or trip.available_seats < requested_seats:
        return None, ("No seats available", 409)

    trip.available_seats -= requested_seats
    if trip.available_seats == 0:
        trip.status = "booked"
    booking = Booking(
        trip_id=trip.id,
        driver_id=trip.driver_id,
        passenger_name=str(payload.get("passenger_name", "")).strip(),
        passenger_phone=str(payload.get("passenger_phone", "")).strip(),
        passenger_uid=passenger_uid,
        from_location=trip.from_location,
        to_location=trip.to_location,
        requested_seats=requested_seats,
        status="pending",
    )
    db.session.add(booking)
    db.session.commit()

    socketio.emit("trip_updated", trip.to_dict())
    socketio.emit("passenger_booked", booking.to_dict())
    send_push(
        trip.owner_uid,
        "Дархости нави брон",
        f'{booking.passenger_name or booking.passenger_phone} ҷойи сафарро брон кард',
        {"type": "alert", "event": "booking_request", "booking_id": booking.id},
    )
    return {"booking": booking.to_dict(), "trip": trip.to_dict()}, None


@app.route("/api/bookings", methods=["POST"])
def create_booking():
    payload = request.get_json(silent=True) or {}
    passenger_uid, auth_error = _optional_firebase_uid_from_request()
    if auth_error:
        return auth_error
    result, error = _create_booking(payload, passenger_uid=passenger_uid)
    if error:
        message, status = error
        return jsonify({"ok": False, "error": message}), status
    return jsonify({"ok": True, **result}), 201


@app.route("/api/bookings/<string:booking_id>/decision", methods=["POST"])
def decide_booking(booking_id: str):
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    payload = request.get_json(silent=True) or {}
    booking = db.session.get(Booking, booking_id)
    if booking is None:
        return jsonify({"ok": False, "error": "Booking not found"}), 404
    trip = db.session.get(Trip, booking.trip_id)
    if trip is None or trip.owner_uid != owner_uid:
        return jsonify({"ok": False, "error": "Not authorized"}), 403
    if trip.status == "completed":
        return jsonify({"ok": False, "error": "Trip is already completed"}), 409
    decision = str(payload.get("decision", "")).strip().lower()
    if decision not in {"approved", "rejected"}:
        return jsonify({"ok": False, "error": "Invalid decision"}), 400
    booking.status = decision
    db.session.commit()
    socketio.emit("booking_decision", booking.to_dict())
    send_push(
        booking.passenger_uid,
        "Тағйири ҳолати брон",
        "Брон тасдиқ шуд" if booking.status == "approved" else "Брон рад карда шуд",
        {"type": "alert", "event": "booking_decision", "booking_id": booking.id},
    )
    return jsonify({"ok": True, "booking": booking.to_dict()})


@app.route("/api/bookings/<string:booking_id>/message", methods=["POST"])
def message_booking(booking_id: str):
    owner_uid, error = _firebase_uid_from_request()
    if error:
        return error
    booking = db.session.get(Booking, booking_id)
    trip = db.session.get(Trip, booking.trip_id) if booking else None
    if booking is None or trip is None or trip.owner_uid != owner_uid:
        return jsonify({"ok": False, "error": "Not authorized"}), 403
    message = str((request.get_json(silent=True) or {}).get("message", "")).strip()
    if not message:
        return jsonify({"ok": False, "error": "Message is required"}), 400
    booking.driver_message = message[:500]
    db.session.commit()
    payload = booking.to_dict()
    socketio.emit("booking_message", payload, room=f"passenger:{booking.passenger_phone}")
    send_push(booking.passenger_uid, "Паёми ронанда", message, {"type": "alert", "event": "booking_message", "booking_id": booking.id})
    return jsonify({"ok": True, "booking": payload})


@app.route("/api/reviews", methods=["POST"])
def create_review():
    payload = request.get_json(silent=True) or {}
    booking_id = str(payload.get("booking_id", "")).strip()
    passenger_phone = str(payload.get("passenger_phone", "")).strip()
    booking = db.session.get(Booking, booking_id)
    if booking is None or booking.status != "approved":
        return jsonify({"ok": False, "error": "Approved booking not found"}), 404
    if passenger_phone != booking.passenger_phone:
        return jsonify({"ok": False, "error": "Not authorized"}), 403

    trip = db.session.get(Trip, booking.trip_id)
    if trip is None or trip.status != "completed":
        return jsonify({"ok": False, "error": "Trip is not completed"}), 409

    try:
        rating = int(payload.get("rating", 0))
    except (TypeError, ValueError):
        rating = 0
    if rating < 1 or rating > 5:
        return jsonify({"ok": False, "error": "Rating must be between 1 and 5"}), 400
    if Review.query.filter_by(booking_id=booking.id).first() is not None:
        return jsonify({"ok": False, "error": "Review already submitted"}), 409

    review = Review(
        trip_id=trip.id,
        booking_id=booking.id,
        driver_id=booking.driver_id,
        passenger_phone=booking.passenger_phone,
        rating=rating,
        text=str(payload.get("text", "")).strip(),
    )
    db.session.add(review)
    db.session.commit()

    average = db.session.query(func.avg(Review.rating)).filter_by(
        driver_id=trip.driver_id,
    ).scalar() or 0
    review_payload = {
        "driver_id": trip.driver_id,
        "rating": float(average),
        "review": review.to_dict(),
    }
    socketio.emit("review_created", review_payload, room=f"driver:{trip.driver_id}")
    return jsonify({"ok": True, **review_payload}), 201


# ---------------------------------------------------------------------------
# Socket.IO handlers
# ---------------------------------------------------------------------------

@socketio.on("connect")
def on_connect():
    user_id = request.args.get("user_id", "").strip()
    role = request.args.get("role", "").strip()
    if user_id and role:
        join_room(f"{role}:{user_id}")
    print(f"[socket] client connected: {request.sid}")


@socketio.on("disconnect")
def on_disconnect():
    print(f"[socket] client disconnected: {request.sid}")


@socketio.on("post_trip")
def handle_post_trip(data):
    """Driver publishes a new trip; broadcast it to everyone."""
    data = data or {}
    trip = Trip(
        driver_id=str(data.get("driver_id", data.get("driver_phone", ""))),
        driver_name=str(data.get("driver_name", "")),
        driver_phone=str(data.get("driver_phone", "")),
        from_location=str(data.get("from_location", "")),
        to_location=str(data.get("to_location", "")),
        price=int(data.get("price") or 0),
        available_seats=int(data.get("available_seats") or 0),
        departure_time=str(data.get("departure_time", "")),
        duration_minutes=int(data.get("duration_minutes") or 0),
        car_brand=_optional_trip_string(data.get("car_brand")),
        car_model=_optional_trip_string(data.get("car_model")),
        car_color=_optional_trip_string(data.get("car_color")),
        car_plate=_optional_trip_string(data.get("car_plate")),
        status="active",
    )
    db.session.add(trip)
    db.session.commit()
    socketio.emit("new_trip", trip.to_dict())
    return {"ok": True, "trip": trip.to_dict()}


@socketio.on("get_trips")
def handle_get_trips(data):
    """Passenger requests the active trips (optionally filtered by from/to)."""
    data = data or {}
    query = Trip.query.filter(Trip.status == "active")
    from_loc = str(data.get("from", "")).strip()
    to_loc = str(data.get("to", "")).strip()
    # STRICT route filtering with `ilike` (same as the REST endpoint).
    trips = _filter_trips_by_route(
        query.order_by(Trip.created_at.desc()).all(), from_loc, to_loc
    )
    emit("trips_list", {"trips": [t.to_dict() for t in trips]})


@socketio.on("book_trip")
def handle_book_trip(data):
    """Passenger books a seat on a trip."""
    result, error = _create_booking(data or {})
    if error:
        message, _ = error
        return {"ok": False, "error": message}
    booking = result["booking"]
    trip = result["trip"]
    emit(
        "booking_confirmed",
        {
            "ok": True,
            "trip_id": trip["id"],
            "passenger_name": booking["passenger_name"],
        },
    )
    return {"ok": True, "trip": trip}


@socketio.on("delete_trip")
def handle_delete_trip(data):
    """Driver deletes a trip; remove it from the database and broadcast
    `trip_deleted` with {"id": ...} to ALL connected users."""
    trip_id = None
    if isinstance(data, dict):
        trip_id = data.get("trip_id") or data.get("id")
    elif data is not None:
        trip_id = data
    if trip_id is None:
        return {"ok": False, "error": "trip_id is required"}
    token = str(data.get("id_token", "")).strip() if isinstance(data, dict) else ""
    if not token:
        return {"ok": False, "error": "Authentication required"}
    try:
        owner_uid = _firebase_uid_for_token(token)
    except Exception:
        return {"ok": False, "error": "Not authorized"}
    trip = db.session.get(Trip, str(trip_id))
    if trip is not None and trip.owner_uid != owner_uid:
        return {"ok": False, "error": "Not authorized"}
    deleted = _delete_trip_by_id(trip_id)
    if deleted:
        return {"ok": True, "id": str(trip_id)}
    return {"ok": False, "error": "Trip not found"}


@socketio.on("end_trip_broadcast")
def handle_end_trip_broadcast(data):
    data = data or {}
    trip_id = str(data.get("trip_id", "")).strip()
    token = str(data.get("id_token", "")).strip()
    if not token:
        return {"ok": False, "error": "Authentication required"}
    try:
        owner_uid = _firebase_uid_for_token(token)
    except Exception:
        return {"ok": False, "error": "Not authorized"}
    trip, created, error = _complete_trip_for_owner(trip_id, owner_uid)
    if error:
        response, status = error
        return {"ok": False, "error": response.get_json().get("error"), "status": status}
    if created:
        _emit_trip_completed(trip)
    return {"ok": True, "trip_id": trip.id}


if __name__ == "__main__":
    port = int(os.environ.get("PORT", 5000))
    socketio.run(app, host="0.0.0.0", port=port, debug=False)

