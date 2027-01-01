"""Database models for the InterTaxi backend."""

import json
import uuid
from datetime import datetime, timedelta, timezone
from flask import has_request_context, request
from flask_sqlalchemy import SQLAlchemy
from sqlalchemy import text

db = SQLAlchemy()


class UserProfile(db.Model):
    __tablename__ = 'user_profiles'

    uid = db.Column(db.String(128), primary_key=True)
    avatar_url = db.Column(db.String(512), nullable=True)
    push_token = db.Column(db.String(512), nullable=True)
    first_name = db.Column(db.String(128), nullable=True)
    last_name = db.Column(db.String(128), nullable=True)
    phone = db.Column(db.String(32), nullable=True)
    birth_year = db.Column(db.String(8), nullable=True)
    gender = db.Column(db.String(32), nullable=True)
    role = db.Column(db.String(16), nullable=True)
    registration_step = db.Column(db.String(32), nullable=True)

    def to_dict(self):
        return {
            'uid': self.uid, 'avatar_url': _upload_url(self.avatar_url),
            'first_name': self.first_name, 'last_name': self.last_name,
            'phone': self.phone, 'birth_year': self.birth_year,
            'gender': self.gender, 'role': self.role,
            'registration_step': self.registration_step,
        }


class Trip(db.Model):
    """Represents a driver's trip announcement.

    Fields:
        id: Unique identifier (UUID string).
        driver_id: Socket.IO user identifier of the posting driver.
        driver_name: Display name of the driver.
        driver_phone: Contact phone number of the driver.
        from_location: Origin city / location name.
        to_location: Destination city / location name.
        departure_time: ISO-8601 datetime string of scheduled departure.
        price: Price per seat (integer, in somoni).
        available_seats: Number of seats currently available.
        status: Either 'active' or 'booked'.
        created_at: Timestamp when the record was created.
    """

    __tablename__ = 'trips'

    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    driver_id = db.Column(db.String(128), nullable=False, index=True)
    driver_name = db.Column(db.String(128), nullable=False, default='')
    driver_phone = db.Column(db.String(32), nullable=False, default='')
    from_location = db.Column(db.String(256), nullable=False)
    to_location = db.Column(db.String(256), nullable=False)
    departure_time = db.Column(db.String(64), nullable=False)
    duration_minutes = db.Column(db.Integer, nullable=False, default=0)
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
    price = db.Column(db.Integer, nullable=False, default=0)
    available_seats = db.Column(db.Integer, nullable=False, default=0)
    status = db.Column(db.String(16), nullable=False, default='active')
    owner_uid = db.Column(db.String(128), nullable=True, index=True)
    women_families = db.Column(db.Boolean, nullable=False, default=False)
    # Seats the driver gave to people who got in without a booking.
    street_passengers = db.Column(db.Integer, nullable=False, default=0)
    # Somoni for one parcel; 0 when the driver takes none.
    parcel_price = db.Column(db.Integer, nullable=False, default=0)
    # JSON list of the towns on the way, in driving order; '' for none.
    # Each has a name and a share: how far along the route it is, in 1/1000.
    stops = db.Column(db.Text, nullable=False, default='')
    started_at = db.Column(db.DateTime, nullable=True)
    completed_at = db.Column(db.DateTime, nullable=True)
    created_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow)

    def to_dict(self, include_phone=False):
        """Serialize the trip to a plain dictionary for JSON / Socket.IO.

        The phone is left empty unless the reader may see it: most of these
        dictionaries are public lists and broadcasts.
        """
        rating, rating_count = driver_rating(self.driver_id)
        taken, pending_seats, approved_seats = seat_usage(self.id)
        completed, cancelled = driver_record(self.owner_uid)
        car_photos = [
            self.car_photo_front,
            self.car_photo_rear,
            self.car_photo_side,
        ]
        car_photo_thumbs = [
            self.car_thumb_front,
            self.car_thumb_rear,
            self.car_thumb_side,
        ]
        return {
            'id': self.id,
            'driver_id': self.driver_id,
            'driver_name': self.driver_name,
            'driver_phone': self.driver_phone if include_phone else '',
            'driver_rating': rating,
            'driver_rating_count': rating_count,
            'driver_completed_trips': completed,
            'driver_cancelled_trips': cancelled,
            'women_families': bool(self.women_families),
            'parcel_price': self.parcel_price or 0,
            'taken_seats': taken,
            'free_seats': max((self.available_seats or 0) - pending_seats, 0),
            'seat_total': (self.available_seats or 0) + approved_seats
            + (self.street_passengers or 0),
            'street_passengers': self.street_passengers or 0,
            'driver_avatar_url': UserProfile.query.filter_by(uid=self.owner_uid).with_entities(UserProfile.avatar_url).scalar() if self.owner_uid else None,
            'from_location': self.from_location,
            'to_location': self.to_location,
            'stops': trip_stops(self),
            'departure_time': self.departure_time,
            'duration_minutes': self.duration_minutes,
            'car_brand': self.car_brand,
            'car_model': self.car_model,
            'car_color': self.car_color,
            'car_plate': self.car_plate,
            'car_photo_front': _upload_url(self.car_photo_front),
            'car_photo_rear': _upload_url(self.car_photo_rear),
            'car_photo_side': _upload_url(self.car_photo_side),
            'car_thumb_front': _upload_url(self.car_thumb_front),
            'car_thumb_rear': _upload_url(self.car_thumb_rear),
            'car_thumb_side': _upload_url(self.car_thumb_side),
            'car_photos': [_upload_url(path) for path in car_photos],
            'car_photo_thumbs': [_upload_url(path) for path in car_photo_thumbs],
            'price': self.price,
            'available_seats': self.available_seats,
            'status': self.status,
            'started_at': self.started_at.isoformat() + 'Z' if self.started_at else None,
            'completed_at': self.completed_at.isoformat() + 'Z' if self.completed_at else None,
            'created_at': self.created_at.isoformat() if self.created_at else '',
        }


def trip_stops(trip):
    """The towns where the driver also takes passengers, in driving order."""
    return json.loads(trip.stops) if trip.stops else []


def same_place(first, second):
    # Compared in Python: SQLite cannot lower-case Cyrillic letters.
    return (
        ' '.join(str(first).split()).casefold()
        == ' '.join(str(second).split()).casefold()
    )


def trip_part(trip, from_location, to_location):
    """The part of the route between two places, or None if it is not driven.

    The price follows the distance. lib/utils/trip_part.dart shows passengers
    the same numbers, so both must change together.
    """
    points = [
        (trip.from_location, 0),
        *((stop['name'], stop['share']) for stop in trip_stops(trip)),
        (trip.to_location, 1000),
    ]
    start = next((p for p in points if same_place(p[0], from_location)), None)
    end = next((p for p in points if same_place(p[0], to_location)), None)
    if start is None or end is None or start[1] >= end[1]:
        return None
    price = trip.price or 0
    share = end[1] - start[1]
    return {
        'from_location': start[0],
        'to_location': end[0],
        'price': max((price * share + 500) // 1000, min(price, 5)),
        'delay_minutes': ((trip.duration_minutes or 0) * start[1] + 500) // 1000,
    }


def pickup_time(trip, from_location):
    """When the car is expected at the place where the passenger gets in."""
    part = trip_part(trip, from_location, trip.to_location)
    if not part or not part['delay_minutes']:
        return trip.departure_time
    try:
        departure = datetime.fromisoformat(str(trip.departure_time).strip())
    except ValueError:
        return trip.departure_time
    return (departure + timedelta(minutes=part['delay_minutes'])).isoformat()


def driver_rating(driver_id):
    """Average stars (one decimal) and the number of reviews of a driver."""
    if not driver_id:
        return 0, 0
    average, count = db.session.query(
        db.func.avg(Review.rating), db.func.count(Review.id)
    ).filter(Review.driver_id == driver_id).one()
    return (round(float(average), 1), count) if count else (0, 0)


# Places a passenger can sit; the third row exists only in bigger cars.
SEAT_CODES = (
    'front', 'back_left', 'back_middle', 'back_right',
    'third_1', 'third_2', 'third_3', 'third_4',
)


def split_seats(value):
    return [code for code in str(value or '').split(',') if code]


def seat_usage(trip_id):
    """Taken places, and how many seats wait for an answer or are approved."""
    taken, counts = set(), {'pending': 0, 'approved': 0}
    for status, seats, number in db.session.query(
        Booking.status, Booking.seats, Booking.requested_seats
    ).filter(Booking.trip_id == trip_id, Booking.status.in_(tuple(counts))):
        taken.update(split_seats(seats))
        counts[status] += number or 0
    return sorted(taken), counts['pending'], counts['approved']


def _upload_url(path):
    if not path:
        return ''
    if has_request_context():
        return f'{request.url_root.rstrip("/")}/{path.lstrip("/")}'
    return path


class AvatarImage(db.Model):
    """A profile picture kept in the database.

    The server's disk is emptied on every restart, so the uploaded file alone
    would disappear.
    """

    __tablename__ = 'avatar_images'

    filename = db.Column(db.String(255), primary_key=True)
    uid = db.Column(db.String(128), nullable=False, index=True)
    data = db.Column(db.LargeBinary, nullable=False)


class CarImage(db.Model):
    """A car photo kept in the database, for the same reason as AvatarImage.

    [filename] is made from the picture itself, so a driver who sends the same
    photo with every trip is stored only once.
    """

    __tablename__ = 'car_images'

    filename = db.Column(db.String(255), primary_key=True)
    data = db.Column(db.LargeBinary, nullable=False)


def _driver_avatar_url(trip_id):
    owner_uid = Trip.query.filter_by(id=trip_id).with_entities(Trip.owner_uid).scalar()
    if not owner_uid:
        return ''
    return _upload_url(
        UserProfile.query.filter_by(uid=owner_uid).with_entities(UserProfile.avatar_url).scalar()
    )


class Booking(db.Model):
    """A passenger booking stored for the driver's Messages page."""

    __tablename__ = 'bookings'

    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    trip_id = db.Column(db.String(36), nullable=False, index=True)
    driver_id = db.Column(db.String(128), nullable=False, index=True)
    passenger_name = db.Column(db.String(128), nullable=False, default='')
    passenger_phone = db.Column(db.String(32), nullable=False, default='')
    passenger_uid = db.Column(db.String(128), nullable=True, index=True)
    from_location = db.Column(db.String(256), nullable=False, default='')
    to_location = db.Column(db.String(256), nullable=False, default='')
    status = db.Column(db.String(16), nullable=False, default='pending')
    decision_message = db.Column(db.String(255), nullable=False, default='')
    driver_message = db.Column(db.String(500), nullable=False, default='')
    requested_seats = db.Column(db.Integer, nullable=False, default=1)
    # Somoni for one seat on a part of the route; 0 means the trip's price.
    seat_price = db.Column(db.Integer, nullable=False, default=0)
    # Chosen places from SEAT_CODES, comma separated; '' from older apps.
    seats = db.Column(db.String(128), nullable=False, default='')
    # 'seat', or 'parcel' for something sent without a person.
    kind = db.Column(db.String(8), nullable=False, default='seat')
    parcel_description = db.Column(db.String(200), nullable=False, default='')
    receiver_name = db.Column(db.String(128), nullable=False, default='')
    receiver_phone = db.Column(db.String(32), nullable=False, default='')
    # Why the passenger cancelled; '' unless the status is 'cancelled'.
    cancel_reason = db.Column(db.String(16), nullable=False, default='')
    # The driver marked that the passenger did not come.
    no_show = db.Column(db.Boolean, nullable=False, default=False)
    # Something the passenger left in the car; lost_item_status is '' until
    # reported, then 'open', 'found' or 'not_found'.
    lost_item = db.Column(db.String(200), nullable=False, default='')
    lost_item_status = db.Column(db.String(10), nullable=False, default='')
    # 'station', 'home', or '' for bookings made without a choice.
    pickup = db.Column(db.String(16), nullable=False, default='')
    # "Clear messages" only hides the booking from the side that cleared it.
    hidden_for_driver = db.Column(db.Boolean, nullable=False, default=False)
    hidden_for_passenger = db.Column(db.Boolean, nullable=False, default=False)
    created_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow)

    def to_dict(self, for_driver=False):
        """A passenger reads the driver's phone once booked, unless refused."""
        phone = ''
        if for_driver or self.status in ('pending', 'approved'):
            phone = Trip.query.filter_by(id=self.trip_id).with_entities(
                Trip.driver_phone
            ).scalar() or ''
        rating, rating_count = driver_rating(
            Trip.query.filter_by(id=self.trip_id).with_entities(Trip.driver_id).scalar()
        )
        data = {
            'id': self.id,
            'cancel_reason': self.cancel_reason,
            'no_show': bool(self.no_show),
            'lost_item': self.lost_item,
            'lost_item_status': self.lost_item_status,
            'trip_id': self.trip_id,
            'driver_id': self.driver_id,
            'driver_phone': phone,
            'driver_rating': rating,
            'driver_rating_count': rating_count,
            'driver_avatar_url': _driver_avatar_url(self.trip_id),
            'passenger_name': self.passenger_name,
            'passenger_phone': self.passenger_phone,
            'passenger_avatar_url': UserProfile.query.filter_by(uid=self.passenger_uid).with_entities(UserProfile.avatar_url).scalar() if self.passenger_uid else None,
            'from_location': self.from_location,
            'to_location': self.to_location,
            'status': self.status,
            'decision_message': self.decision_message,
            'driver_message': self.driver_message,
            'requested_seats': self.requested_seats,
            'seats': split_seats(self.seats),
            'kind': self.kind,
            'parcel_description': self.parcel_description,
            'receiver_name': self.receiver_name,
            'receiver_phone': self.receiver_phone,
            'pickup': self.pickup,
            'created_at': self.created_at.isoformat() if self.created_at else '',
        }
        # What the passenger may pass on to family about the ride.
        trip = db.session.get(Trip, self.trip_id)
        if trip:
            data.update(
                driver_name=trip.driver_name,
                departure_time=pickup_time(trip, self.from_location),
                seat_price=self.seat_price or trip.price,
                car_brand=trip.car_brand,
                car_model=trip.car_model,
                car_color=trip.car_color,
                car_plate=trip.car_plate,
            )
        # Only a driver is warned about a passenger.
        if for_driver:
            data['passenger_no_shows'] = passenger_no_shows(self)
        return data


NO_SHOW_MEMORY = timedelta(days=90)


def passenger_no_shows(booking):
    """How often this passenger did not come to other recent rides."""
    if not booking.passenger_uid:
        return 0
    return Booking.query.filter(
        Booking.passenger_uid == booking.passenger_uid,
        Booking.id != booking.id,
        Booking.no_show.is_(True),
        Booking.created_at >= datetime.utcnow() - NO_SHOW_MEMORY,
    ).count()


class DriverStat(db.Model):
    """Trips a driver finished, and those cancelled on accepted passengers."""

    __tablename__ = 'driver_stats'

    uid = db.Column(db.String(128), primary_key=True)
    completed = db.Column(db.Integer, nullable=False, default=0)
    cancelled = db.Column(db.Integer, nullable=False, default=0)


def driver_record(uid):
    """(completed, cancelled) trips. Rides from before counting come from earnings."""
    if not uid:
        return 0, 0
    stat = db.session.get(DriverStat, uid)
    if stat:
        return stat.completed, stat.cancelled
    return Earning.query.filter_by(owner_uid=uid).count(), 0


class UserBlock(db.Model):
    """Two accounts that must not book each other."""

    __tablename__ = 'user_blocks'
    __table_args__ = (db.UniqueConstraint('blocker_uid', 'blocked_uid'),)

    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    blocker_uid = db.Column(db.String(128), nullable=False, index=True)
    blocked_uid = db.Column(db.String(128), nullable=False, index=True)
    created_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow)


def is_blocked(first_uid, second_uid):
    """Whether either of the two has blocked the other."""
    if not first_uid or not second_uid:
        return False
    return UserBlock.query.filter(
        db.or_(
            db.and_(UserBlock.blocker_uid == first_uid, UserBlock.blocked_uid == second_uid),
            db.and_(UserBlock.blocker_uid == second_uid, UserBlock.blocked_uid == first_uid),
        )
    ).first() is not None


class UserReport(db.Model):
    """A complaint about a driver or a passenger, read by the administrator."""

    __tablename__ = 'user_reports'

    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    reporter_uid = db.Column(db.String(128), nullable=False, index=True)
    reported_uid = db.Column(db.String(128), nullable=False, index=True)
    booking_id = db.Column(db.String(36), nullable=False, default='')
    trip_id = db.Column(db.String(36), nullable=False, default='')
    reason = db.Column(db.String(16), nullable=False)
    note = db.Column(db.String(300), nullable=False, default='')
    created_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow, index=True)


class RouteAlert(db.Model):
    """A passenger waiting to hear about the next trip on a route."""

    __tablename__ = 'route_alerts'

    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    passenger_uid = db.Column(db.String(128), nullable=False, index=True)
    from_location = db.Column(db.String(256), nullable=False)
    to_location = db.Column(db.String(256), nullable=False)
    created_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow)


class FavoriteDriver(db.Model):
    """A driver a passenger wants to travel with again."""

    __tablename__ = 'favorite_drivers'
    __table_args__ = (
        db.UniqueConstraint('passenger_uid', 'driver_uid', name='uq_favorite_driver'),
    )

    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    passenger_uid = db.Column(db.String(128), nullable=False, index=True)
    driver_uid = db.Column(db.String(128), nullable=False, index=True)
    created_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow)


class Review(db.Model):
    """One passenger review for one completed booking."""

    __tablename__ = 'reviews'

    id = db.Column(db.String(64), primary_key=True, default=lambda: str(uuid.uuid4()))
    trip_id = db.Column(db.String(64), nullable=False, index=True)
    booking_id = db.Column(db.String(64), unique=True, nullable=False)
    driver_id = db.Column(db.String(128), nullable=False, index=True)
    passenger_phone = db.Column(db.String(32), nullable=False)
    rating = db.Column(db.Integer, nullable=False)
    text = db.Column(db.Text, nullable=False, default='')

    def to_dict(self):
        return {
            'id': self.id,
            'trip_id': self.trip_id,
            'booking_id': self.booking_id,
            'driver_id': self.driver_id,
            'passenger_phone': self.passenger_phone,
            'rating': self.rating,
            'text': self.text,
        }


class Earning(db.Model):
    """Immutable earnings snapshot recorded when a driver's trip completes."""

    __tablename__ = 'earnings'

    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    trip_id = db.Column(db.String(36), unique=True, nullable=False, index=True)
    driver_id = db.Column(db.String(128), nullable=False, index=True)
    owner_uid = db.Column(db.String(128), nullable=False, index=True)
    from_location = db.Column(db.String(256), nullable=False, default='')
    to_location = db.Column(db.String(256), nullable=False, default='')
    seats = db.Column(db.Integer, nullable=False, default=0)
    price_per_seat = db.Column(db.Integer, nullable=False, default=0)
    amount = db.Column(db.Integer, nullable=False, default=0)
    created_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow, index=True)

    def to_dict(self):
        return {
            'id': self.id,
            'trip_id': self.trip_id,
            'driver_id': self.driver_id,
            'from_location': self.from_location,
            'to_location': self.to_location,
            'seats': self.seats,
            'price_per_seat': self.price_per_seat,
            'amount': self.amount,
            'earnings': self.amount,
            'completed_at': self.created_at.isoformat() + 'Z' if self.created_at else None,
            'created_at': self.created_at.isoformat() + 'Z' if self.created_at else None,
        }


class DriverVerification(db.Model):
    __tablename__ = 'driver_verifications'
    __table_args__ = (
        db.UniqueConstraint('driver_id', 'idempotency_key', name='uq_verification_driver_idempotency'),
        db.Index(
            'uq_driver_one_pending_verification', 'driver_id', unique=True,
            postgresql_where=text("status = 'pending'"),
            sqlite_where=text("status = 'pending'"),
        ),
    )

    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    driver_id = db.Column(db.String(128), nullable=False, index=True)
    driver_name = db.Column(db.String(128), nullable=False, default='')
    driver_phone = db.Column(db.String(32), nullable=False, default='')
    document_type = db.Column(db.String(24), nullable=False)
    document_image_key = db.Column(db.String(255), nullable=False)
    selfie_image_key = db.Column(db.String(255), nullable=False)
    status = db.Column(db.String(16), nullable=False, default='pending', index=True)
    reject_reason = db.Column(db.String(500), nullable=True)
    reviewed_by = db.Column(db.String(128), nullable=True)
    reviewed_at = db.Column(db.DateTime(timezone=True), nullable=True)
    idempotency_key = db.Column(db.String(64), nullable=False)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False, default=lambda: datetime.now(timezone.utc), index=True)
    updated_at = db.Column(db.DateTime(timezone=True), nullable=False, default=lambda: datetime.now(timezone.utc), onupdate=lambda: datetime.now(timezone.utc))

    def to_driver_dict(self):
        return {
            'id': self.id,
            'document_type': self.document_type,
            'status': self.status,
            'reject_reason': self.reject_reason,
            'created_at': self.created_at.isoformat() if self.created_at else None,
            'updated_at': self.updated_at.isoformat() if self.updated_at else None,
        }

    def to_admin_dict(self):
        return {
            **self.to_driver_dict(),
            'driver_id': self.driver_id,
            'driver_name': self.driver_name,
            'driver_phone': self.driver_phone,
            'reviewed_by': self.reviewed_by,
            'reviewed_at': self.reviewed_at.isoformat() if self.reviewed_at else None,
        }


class DriverNotification(db.Model):
    __tablename__ = 'notifications'
    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    driver_id = db.Column(db.String(128), nullable=False, index=True)
    verification_id = db.Column(db.String(36), nullable=True, index=True)
    message = db.Column(db.String(500), nullable=False)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False, default=lambda: datetime.now(timezone.utc), index=True)
    read_at = db.Column(db.DateTime(timezone=True), nullable=True)

    def to_dict(self):
        return {
            'id': self.id,
            'verification_id': self.verification_id,
            'message': self.message,
            'created_at': self.created_at.isoformat() if self.created_at else None,
            'read_at': self.read_at.isoformat() if self.read_at else None,
        }


class VerificationSubmissionAttempt(db.Model):
    __tablename__ = 'verification_submission_attempts'
    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    driver_id = db.Column(db.String(128), nullable=False, index=True)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False, default=lambda: datetime.now(timezone.utc), index=True)


class VerificationAuditLog(db.Model):
    __tablename__ = 'audit_logs'
    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    verification_id = db.Column(db.String(36), nullable=False, index=True)
    actor_admin_id = db.Column(db.String(36), nullable=False, index=True)
    action = db.Column(db.String(16), nullable=False)
    reason = db.Column(db.String(500), nullable=True)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False, default=lambda: datetime.now(timezone.utc), index=True)


class AdminAccount(db.Model):
    __tablename__ = 'admin_accounts'
    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    username = db.Column(db.String(120), unique=True, nullable=False)
    password_hash = db.Column(db.String(512), nullable=False)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False, default=lambda: datetime.now(timezone.utc))


class AdminSession(db.Model):
    __tablename__ = 'admin_sessions'
    token_hash = db.Column(db.String(64), primary_key=True)
    admin_id = db.Column(db.String(36), nullable=False, index=True)
    expires_at = db.Column(db.DateTime(timezone=True), nullable=False, index=True)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False, default=lambda: datetime.now(timezone.utc))


class AdminLoginAttempt(db.Model):
    """Persistent rate-limit counters shared by all application instances."""
    __tablename__ = 'admin_login_attempts'
    id = db.Column(db.String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    fingerprint = db.Column(db.String(64), nullable=False, index=True)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False, default=lambda: datetime.now(timezone.utc), index=True)
