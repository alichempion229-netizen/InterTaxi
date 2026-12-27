"""Backend tests for driver verification and its server side gate."""

import io
import os
import sys
import tempfile
import unittest
import uuid
from unittest.mock import patch
from datetime import datetime, timedelta, timezone

from PIL import Image
from sqlalchemy import create_engine, text

_database_directory = tempfile.TemporaryDirectory(prefix='intertaxi-verification-')
_database_path = os.path.join(_database_directory.name, 'verification.sqlite')
os.environ['DATABASE_URL'] = f"sqlite:///{_database_path.replace(os.sep, '/')}"
os.environ.pop('ADMIN_AUTH_DISABLED', None)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import app as backend  # noqa: E402


class DriverVerificationTest(unittest.TestCase):
    def setUp(self):
        self.storage = tempfile.TemporaryDirectory(prefix='intertaxi-private-')
        backend.VERIFICATION_STORAGE_ROOT = self.storage.name
        with backend.app.app_context():
            backend.db.drop_all()
            backend.db.create_all()
        self.client = backend.app.test_client()
        self.original_verifier = backend._firebase_uid_for_token
        backend._firebase_uid_for_token = lambda token: token.removeprefix('driver:')

    def tearDown(self):
        backend._firebase_uid_for_token = self.original_verifier
        with backend.app.app_context():
            backend.db.session.remove()
        self.storage.cleanup()

    @staticmethod
    def driver_headers(uid='driver-a'):
        return {'Authorization': f'Bearer driver:{uid}'}

    @staticmethod
    def make_jpeg():
        image = Image.new('RGB', (16, 12), color=(30, 120, 220))
        content = io.BytesIO()
        image.save(content, 'JPEG')
        content.seek(0)
        return content

    def submit(self, key=None, document_type='passport', headers=None):
        return self.client.post(
            '/api/driver/verifications',
            headers=headers or self.driver_headers(),
            data={
                'document_type': document_type,
                'idempotency_key': key or str(uuid.uuid4()),
                'document_image': (self.make_jpeg(), 'document.jpg'),
                'selfie_image': (self.make_jpeg(), 'selfie.jpg'),
            },
            content_type='multipart/form-data',
        )

    def create_admin(self):
        with backend.app.app_context():
            backend.db.session.add(backend.AdminAccount(
                username='reviewer',
                password_hash=backend._password_hash('correct horse battery staple'),
            ))
            backend.db.session.commit()
        login = self.client.post('/api/admin/login', json={
            'username': 'reviewer', 'password': 'correct horse battery staple',
        })
        self.assertEqual(login.status_code, 200, login.get_json())
        return {'Authorization': f"Bearer {login.get_json()['access_token']}"}

    def test_submission_is_private_idempotent_and_status_is_server_owned(self):
        key = str(uuid.uuid4())
        first = self.submit(key=key)
        self.assertEqual(first.status_code, 201, first.get_json())
        self.assertEqual(first.get_json()['verification']['status'], 'pending')
        self.assertEqual(self.submit(key=key).get_json()['duplicate'], True)
        status = self.client.get('/api/driver/verification', headers=self.driver_headers())
        self.assertEqual(status.get_json()['verification']['id'], first.get_json()['verification']['id'])
        image_key = None
        with backend.app.app_context():
            record = backend.db.session.get(
                backend.DriverVerification, first.get_json()['verification']['id']
            )
            image_key = record.document_image_key
        self.assertNotIn(image_key, self.client.get(f'/uploads/{image_key}').get_data(as_text=True))
        self.assertFalse(os.path.exists(os.path.join(backend.UPLOAD_ROOT, image_key)))

    def test_invalid_image_and_unknown_document_type_are_rejected(self):
        invalid_type = self.submit(document_type='identity_card')
        self.assertEqual(invalid_type.status_code, 400)
        response = self.client.post(
            '/api/driver/verifications', headers=self.driver_headers(),
            data={
                'document_type': 'passport', 'idempotency_key': str(uuid.uuid4()),
                'document_image': (io.BytesIO(b'not-an-image'), 'fake.jpg'),
                'selfie_image': (self.make_jpeg(), 'selfie.jpg'),
            }, content_type='multipart/form-data',
        )
        self.assertEqual(response.status_code, 400)
        self.assertIn('error', response.get_json())

    def test_oversized_image_is_rejected(self):
        response = self.client.post(
            '/api/driver/verifications', headers=self.driver_headers(),
            data={
                'document_type': 'driving_license',
                'idempotency_key': str(uuid.uuid4()),
                'document_image': (
                    io.BytesIO(b'x' * (backend.MAX_VERIFICATION_IMAGE_BYTES + 1)),
                    'document.jpg',
                ),
                'selfie_image': (self.make_jpeg(), 'selfie.jpg'),
            }, content_type='multipart/form-data',
        )
        self.assertEqual(response.status_code, 413, response.get_json())
        self.assertEqual(response.get_json()['error']['code'], 'IMAGE_TOO_LARGE')

    def test_approved_review_updates_driver_status(self):
        submitted = self.submit()
        verification_id = submitted.get_json()['verification']['id']
        admin_headers = self.create_admin()
        review = self.client.post(
            f'/api/admin/verifications/{verification_id}/approve',
            headers=admin_headers,
        )
        self.assertEqual(review.status_code, 200, review.get_json())
        self.assertEqual(review.get_json()['verification']['status'], 'approved')
        status = self.client.get(
            '/api/driver/verification', headers=self.driver_headers(),
        )
        self.assertEqual(status.get_json()['verification']['status'], 'approved')

    def test_approve_sends_tajik_push_to_driver(self):
        submitted = self.submit()
        verification_id = submitted.get_json()['verification']['id']
        admin_headers = self.create_admin()
        with patch.object(backend, 'send_push') as send_push:
            review = self.client.post(
                f'/api/admin/verifications/{verification_id}/approve',
                headers=admin_headers,
            )
        self.assertEqual(review.status_code, 200, review.get_json())
        send_push.assert_called_once_with(
            'driver-a', 'Табрик!',
            'Дархости шумо қабул шуд. Акнун метавонед ҳамчун ронанда кор кунед.',
            data={'type': 'driver_verification', 'status': 'approved'},
        )

    def test_admin_review_is_one_time_audited_and_notifies_driver(self):
        submitted = self.submit()
        verification_id = submitted.get_json()['verification']['id']
        admin_headers = self.create_admin()
        with patch.object(backend, 'send_push') as send_push:
            review = self.client.post(
                f'/api/admin/verifications/{verification_id}/reject',
                headers=admin_headers, json={'reason': 'The image is not clear'},
            )
        self.assertEqual(review.status_code, 200, review.get_json())
        send_push.assert_called_once_with(
            'driver-a', 'Дархост рад шуд',
            'Дархости шумо қабул нашуд. Лутфан ҳуҷҷатҳоро аз нав равон кунед.',
            data={'type': 'driver_verification', 'status': 'rejected'},
        )
        self.assertEqual(review.get_json()['verification']['status'], 'rejected')
        self.assertEqual(review.get_json()['verification']['reject_reason'], 'The image is not clear')
        self.assertEqual(self.client.post(
            f'/api/admin/verifications/{verification_id}/approve', headers=admin_headers,
        ).status_code, 409)
        notifications = self.client.get('/api/driver/notifications', headers=self.driver_headers())
        self.assertEqual(
            notifications.get_json()['notifications'][0]['message'],
            'Дархости шумо қабул нашуд. Лутфан ҳуҷҷатҳоро аз нав равон кунед.',
        )
        status = self.client.get('/api/driver/verification', headers=self.driver_headers())
        self.assertEqual(status.get_json()['verification']['status'], 'rejected')
        self.assertEqual(status.get_json()['verification']['reject_reason'], 'The image is not clear')
        with backend.app.app_context():
            self.assertEqual(backend.VerificationAuditLog.query.count(), 1)
            self.assertEqual(backend.DriverNotification.query.count(), 1)

    def test_unapproved_driver_cannot_create_or_start_driver_rides(self):
        create = self.client.post('/api/trips', headers=self.driver_headers(), json={
            'from_location': 'A', 'to_location': 'B', 'departure_time': 'later',
            'price': 1, 'available_seats': 1,
        })
        self.assertEqual(create.status_code, 403)
        self.assertEqual(create.get_json()['error']['code'], 'DRIVER_VERIFICATION_REQUIRED')
        start = self.client.post('/api/trips/some-trip/start', headers=self.driver_headers())
        self.assertEqual(start.status_code, 403)

    def approve_driver(self, uid):
        with backend.app.app_context():
            backend.db.session.add(backend.DriverVerification(
                driver_id=uid, document_type='passport',
                document_image_key='', selfie_image_key='', status='approved',
                idempotency_key=f'approved-{uid}',
            ))
            backend.db.session.commit()

    def test_trip_driver_identity_comes_from_firebase_token_not_body(self):
        self.approve_driver('driver-a')
        response = self.client.post('/api/trips', headers=self.driver_headers(), json={
            'driver_id': 'attacker-chosen-id', 'from_location': 'A', 'to_location': 'B',
            'departure_time': 'later', 'price': 1, 'available_seats': 1,
        })
        self.assertEqual(response.status_code, 201, response.get_json())
        self.assertEqual(response.get_json()['trip']['driver_id'], 'driver-a')
        with backend.app.app_context():
            trip = backend.db.session.get(backend.Trip, response.get_json()['trip']['id'])
            self.assertEqual(trip.owner_uid, 'driver-a')

    def test_unapproved_socket_cannot_post_or_accept_and_receives_no_offers(self):
        guest = backend.socketio.test_client(backend.app, auth=None)
        unapproved = backend.socketio.test_client(
            backend.app, auth={'token': 'driver:driver-a'}
        )
        guest.emit('new_order', {'order_id': 'order-1'})
        self.assertFalse(any(item['name'] == 'new_order' for item in unapproved.get_received()))

        unapproved.emit('post_trip', {
            'token': 'driver:driver-a', 'driver_id': 'forged', 'from_location': 'A',
            'to_location': 'B', 'departure_time': 'later', 'price': 1,
            'available_seats': 1,
        })
        errors = [item for item in unapproved.get_received() if item['name'] == 'error']
        self.assertTrue(any(item['args'][0].get('code') == 'DRIVER_VERIFICATION_REQUIRED'
                            for item in errors))
        unapproved.emit('accept_order', {
            'token': 'driver:driver-a', 'order_id': 'order-1',
        })
        errors = [item for item in unapproved.get_received() if item['name'] == 'error']
        self.assertTrue(any(item['args'][0].get('code') == 'DRIVER_VERIFICATION_REQUIRED'
                            for item in errors))
        unapproved.emit('update_location', {
            'token': 'driver:driver-a', 'driver_id': 'forged', 'lat': 1, 'lng': 2,
        })
        errors = [item for item in unapproved.get_received() if item['name'] == 'error']
        self.assertTrue(any(item['args'][0].get('code') == 'DRIVER_VERIFICATION_REQUIRED'
                            for item in errors))
        guest.disconnect()
        unapproved.disconnect()

    def test_only_approved_socket_receives_ride_offers(self):
        self.approve_driver('driver-a')
        approved = backend.socketio.test_client(
            backend.app, auth={'token': 'driver:driver-a'}
        )
        guest = backend.socketio.test_client(backend.app, auth=None)
        passenger = backend.socketio.test_client(backend.app, auth=None)
        passenger.emit('new_order', {
            'order_id': 'order-approved', 'token': 'driver:passenger-a',
        })
        self.assertTrue(any(
            item['name'] == 'new_order' and item['args'][0]['order_id'] == 'order-approved'
            for item in approved.get_received()
        ))
        self.assertFalse(any(
            item['name'] == 'new_order' for item in guest.get_received()
        ))
        passenger.disconnect()
        approved.disconnect()
        guest.disconnect()

    def test_approved_socket_post_uses_firebase_uid_not_payload_driver_id(self):
        self.approve_driver('driver-a')
        approved = backend.socketio.test_client(
            backend.app, auth={'token': 'driver:driver-a'}
        )
        guest = backend.socketio.test_client(backend.app, auth=None)
        approved.emit('post_trip', {
            'token': 'driver:driver-a', 'driver_id': 'forged', 'from_location': 'A',
            'to_location': 'B', 'departure_time': 'later', 'price': 1,
            'available_seats': 1,
        })
        with backend.app.app_context():
            trip = backend.Trip.query.one()
            self.assertEqual(trip.driver_id, 'driver-a')
            self.assertEqual(trip.owner_uid, 'driver-a')
        approved.emit('update_location', {
            'token': 'driver:driver-a', 'driver_id': 'forged', 'lat': 1, 'lng': 2,
        })
        location = next(
            item for item in guest.get_received() if item['name'] == 'update_location'
        )
        self.assertEqual(location['args'][0]['driver_id'], 'driver-a')
        approved.disconnect()
        guest.disconnect()

    def test_admin_login_is_database_rate_limited_and_session_survives_session_reset(self):
        admin_headers = self.create_admin()
        token = admin_headers['Authorization'].removeprefix('Bearer ')
        token_hash = backend.hashlib.sha256(token.encode('utf-8')).hexdigest()
        independent_engine = create_engine(backend.app.config['SQLALCHEMY_DATABASE_URI'])
        try:
            with independent_engine.connect() as connection:
                stored_hash = connection.execute(text(
                    'SELECT token_hash FROM admin_sessions WHERE token_hash = :token_hash'
                ), {'token_hash': token_hash}).scalar_one_or_none()
            self.assertEqual(stored_hash, token_hash)
        finally:
            independent_engine.dispose()
        # Removing SQLAlchemy's scoped session simulates a fresh request/process
        # context; the token still authenticates because its hash is in DB.
        with backend.app.app_context():
            backend.db.session.remove()
        response = self.client.get('/api/admin/verifications', headers=admin_headers)
        self.assertEqual(response.status_code, 200)

        for _ in range(10):
            failed = self.client.post('/api/admin/login', json={
                'username': 'reviewer', 'password': 'incorrect',
            })
            self.assertEqual(failed.status_code, 401)
        limited = self.client.post('/api/admin/login', json={
            'username': 'reviewer', 'password': 'correct horse battery staple',
        })
        self.assertEqual(limited.status_code, 429)
        self.assertEqual(limited.get_json()['error']['code'], 'RATE_LIMITED')

    def test_rejected_driver_can_resubmit_and_approved_driver_is_blocked(self):
        first = self.submit()
        admin_headers = self.create_admin()
        rejected = self.client.post(
            f"/api/admin/verifications/{first.get_json()['verification']['id']}/reject",
            headers=admin_headers, json={'reason': 'Please provide a clearer photo'},
        )
        self.assertEqual(rejected.status_code, 200, rejected.get_json())
        second = self.submit(key=str(uuid.uuid4()))
        self.assertEqual(second.status_code, 201, second.get_json())
        approved = self.client.post(
            f"/api/admin/verifications/{second.get_json()['verification']['id']}/approve",
            headers=admin_headers,
        )
        self.assertEqual(approved.status_code, 200, approved.get_json())
        blocked = self.submit(key=str(uuid.uuid4()))
        self.assertEqual(blocked.status_code, 409)
        self.assertEqual(blocked.get_json()['error']['code'], 'ALREADY_APPROVED')
        create = self.client.post('/api/trips', headers=self.driver_headers(), json={
            'from_location': 'A', 'to_location': 'B', 'departure_time': 'later',
            'price': 1, 'available_seats': 1,
        })
        self.assertEqual(create.status_code, 201, create.get_json())

    def test_submission_rate_limit_counts_previous_rejections(self):
        with backend.app.app_context():
            for index in range(5):
                backend.db.session.add(backend.VerificationSubmissionAttempt(
                    driver_id='driver-a',
                    created_at=datetime.now(timezone.utc) - timedelta(minutes=1),
                ))
            backend.db.session.commit()
        limited = self.submit()
        self.assertEqual(limited.status_code, 429, limited.get_json())
        self.assertEqual(limited.get_json()['error']['code'], 'RATE_LIMITED')

    def test_production_submission_refuses_local_storage(self):
        old_env = {
            key: os.environ.get(key)
            for key in ('APP_ENV', 'RENDER', 'VERIFICATION_STORAGE_BACKEND')
        }
        try:
            os.environ['APP_ENV'] = 'production'
            os.environ.pop('RENDER', None)
            os.environ['VERIFICATION_STORAGE_BACKEND'] = 'local'
            response = self.submit()
            self.assertEqual(response.status_code, 503)
            self.assertEqual(response.get_json()['error']['code'], 'STORAGE_NOT_CONFIGURED')
        finally:
            for key, value in old_env.items():
                if value is None:
                    os.environ.pop(key, None)
                else:
                    os.environ[key] = value

    def test_admin_image_endpoint_requires_authenticated_admin(self):
        submitted = self.submit()
        verification_id = submitted.get_json()['verification']['id']
        denied = self.client.get(
            f'/api/admin/verifications/{verification_id}/images/document'
        )
        self.assertEqual(denied.status_code, 401)
        admin_headers = self.create_admin()
        image_response = self.client.get(
            f'/api/admin/verifications/{verification_id}/images/document',
            headers=admin_headers,
        )
        self.assertEqual(image_response.status_code, 200)
        self.assertEqual(image_response.mimetype, 'image/jpeg')
        self.assertIn('no-store', image_response.headers['Cache-Control'])


if __name__ == '__main__':
    unittest.main()
