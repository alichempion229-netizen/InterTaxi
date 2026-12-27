"""Car photos survive a restart, passengers hear about cancelled trips, and
unauthenticated clients cannot take seats."""

import io
import shutil
import tempfile
import unittest

# Use a throwaway database, as the other tests do.
from test_passenger_features import backend, DRIVER  # noqa: F401

from PIL import Image


class BugFixTests(unittest.TestCase):
    def setUp(self):
        with backend.app.app_context():
            backend.db.drop_all()
            backend.db.create_all()
        self.client = backend.app.test_client()
        self.original_verifier = backend._firebase_uid_for_token
        self.original_root = backend.UPLOAD_ROOT
        self.original_approved = backend._driver_is_approved
        self.original_eligibility = backend._driver_eligibility_error
        self.uploads = tempfile.mkdtemp()
        backend.UPLOAD_ROOT = self.uploads
        backend._firebase_uid_for_token = lambda token: token
        backend._driver_is_approved = lambda uid: uid == DRIVER
        backend._driver_eligibility_error = lambda uid: None
        with backend.app.app_context():
            backend.db.session.add(backend.Trip(
                id='trip-1', driver_id=DRIVER, owner_uid=DRIVER,
                from_location='A', to_location='B', price=10,
                available_seats=3, departure_time='2027-01-01T10:00:00',
            ))
            backend.db.session.commit()

    def tearDown(self):
        backend._firebase_uid_for_token = self.original_verifier
        backend.UPLOAD_ROOT = self.original_root
        backend._driver_is_approved = self.original_approved
        backend._driver_eligibility_error = self.original_eligibility
        shutil.rmtree(self.uploads, ignore_errors=True)
        with backend.app.app_context():
            backend.db.session.remove()

    def headers(self, uid):
        return {'Authorization': f'Bearer {uid}'}

    def upload_photos(self):
        files = {}
        for label, colour in (('front', 'red'), ('rear', 'blue'), ('side', 'green')):
            picture = io.BytesIO()
            Image.new('RGB', (600, 400), colour).save(picture, 'JPEG')
            picture.seek(0)
            files[label] = (picture, f'{label}.jpg')
        response = self.client.post(
            '/api/trips/trip-1/photos', headers=self.headers(DRIVER), data=files,
        )
        self.assertEqual(response.status_code, 200, response.get_json())
        return response.get_json()['trip']

    def test_car_photos_are_served_after_the_disk_is_emptied(self):
        trip = self.upload_photos()
        shutil.rmtree(self.uploads)

        for url in trip['car_photos'] + trip['car_photo_thumbs']:
            path = '/uploads/' + url.split('/uploads/', 1)[1]
            response = self.client.get(path)
            self.assertEqual(response.status_code, 200, path)
            self.assertEqual(response.mimetype, 'image/webp')
            response.close()

    def test_cancelling_a_trip_tells_the_passenger(self):
        booked = self.client.post(
            '/api/bookings', headers=self.headers('passenger-a'),
            json={'trip_id': 'trip-1', 'passenger_phone': '+992900000001'},
        )
        self.assertEqual(booked.status_code, 201)

        deleted = self.client.delete('/api/trips/trip-1', headers=self.headers(DRIVER))

        self.assertEqual(deleted.status_code, 200)
        with backend.app.app_context():
            booking = backend.Booking.query.one()
            self.assertEqual(booking.status, 'rejected')
            self.assertEqual(booking.decision_message, backend.TRIP_CANCELLED_TEXT)

    def test_a_guest_cannot_take_seats(self):
        response = self.client.post('/api/trips/trip-1/book')

        self.assertEqual(response.status_code, 401)
        with backend.app.app_context():
            self.assertEqual(backend.db.session.get(backend.Trip, 'trip-1').available_seats, 3)

    def test_wrong_types_in_a_new_trip_are_rejected_not_crashed(self):
        response = self.client.post(
            '/api/trips', headers=self.headers(DRIVER),
            json={
                'from_location': 'A', 'to_location': 'B',
                'departure_time': '2027-01-01T10:00:00', 'price': 10,
                'available_seats': 2, 'driver_name': 5, 'duration_minutes': 'x',
            },
        )

        self.assertEqual(response.status_code, 201, response.get_json())


if __name__ == '__main__':
    unittest.main()
