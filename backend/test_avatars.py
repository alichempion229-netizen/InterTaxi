"""Profile pictures: they survive a restart and reach the other side."""

import io
import os
import tempfile
import unittest

# Use a throwaway database and upload folder, as the other tests do.
from test_passenger_features import backend, DRIVER  # noqa: F401

from PIL import Image


class AvatarTests(unittest.TestCase):
    def setUp(self):
        with backend.app.app_context():
            backend.db.drop_all()
            backend.db.create_all()
        self.client = backend.app.test_client()
        self.original_verifier = backend._firebase_uid_for_token
        self.original_root = backend.UPLOAD_ROOT
        self.uploads = tempfile.TemporaryDirectory()
        backend.UPLOAD_ROOT = self.uploads.name
        backend._firebase_uid_for_token = lambda token: token

    def tearDown(self):
        backend._firebase_uid_for_token = self.original_verifier
        backend.UPLOAD_ROOT = self.original_root
        self.uploads.cleanup()
        with backend.app.app_context():
            backend.db.session.remove()

    def upload(self, uid):
        picture = io.BytesIO()
        Image.new('RGB', (40, 40), 'red').save(picture, 'PNG')
        picture.seek(0)
        response = self.client.post(
            f'/api/users/{uid}/avatar',
            headers={'Authorization': f'Bearer {uid}'},
            data={'file': (picture, 'a.png')},
        )
        self.assertEqual(response.status_code, 200, response.get_json())
        return response.get_json()['avatar_url'].split('localhost', 1)[1]

    def test_picture_is_served_after_the_disk_is_emptied(self):
        url = self.upload(DRIVER)
        os.remove(os.path.join(self.uploads.name, 'avatars', url.rsplit('/', 1)[1]))

        response = self.client.get(url)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.mimetype, 'image/webp')
        self.assertEqual(Image.open(io.BytesIO(response.data)).size, (40, 40))

    def test_booking_carries_both_pictures(self):
        driver_url = self.upload(DRIVER)
        passenger_url = self.upload('passenger-a')
        with backend.app.test_request_context():
            backend.db.session.add(backend.Trip(
                id='trip-1', driver_id=DRIVER, owner_uid=DRIVER,
                from_location='A', to_location='B',
                departure_time='2027-01-01T10:00:00',
            ))
            booking = backend.Booking(
                trip_id='trip-1', driver_id=DRIVER, passenger_uid='passenger-a',
            )
            backend.db.session.add(booking)
            backend.db.session.commit()
            data = booking.to_dict()

        self.assertTrue(data['driver_avatar_url'].endswith(driver_url))
        self.assertTrue(data['passenger_avatar_url'].endswith(passenger_url))


if __name__ == '__main__':
    unittest.main()
