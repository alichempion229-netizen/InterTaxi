"""A signed-in user can delete their own account and everything kept about them."""

import os
import shutil
import tempfile
import unittest
from unittest import mock

# Use a throwaway database, as the other tests do.
from test_passenger_features import backend, DRIVER  # noqa: F401

PASSENGER = 'passenger-a'
OTHER = 'passenger-b'


class DeleteAccountTests(unittest.TestCase):
    def setUp(self):
        self.uploads = tempfile.mkdtemp()
        self.storage = tempfile.mkdtemp()
        self.firebase = mock.Mock(return_value=True)
        self.pushes = []
        for name, value in {
            'UPLOAD_ROOT': self.uploads,
            'VERIFICATION_STORAGE_ROOT': self.storage,
            '_firebase_uid_for_token': lambda token: token,
            '_delete_firebase_user': self.firebase,
            'send_push': lambda uid, title, body, data=None: self.pushes.append(uid),
        }.items():
            patch = mock.patch.object(backend, name, value, create=True)
            patch.start()
            self.addCleanup(patch.stop)
        self.addCleanup(shutil.rmtree, self.uploads, True)
        self.addCleanup(shutil.rmtree, self.storage, True)
        self.client = backend.app.test_client()
        db = backend.db
        with backend.app.app_context():
            db.drop_all()
            db.create_all()
            for uid in (DRIVER, PASSENGER, OTHER):
                db.session.add(backend.UserProfile(
                    uid=uid, first_name=uid, phone='900000001',
                    avatar_url=f'/uploads/avatars/{uid}.webp', push_token=uid,
                ))
                db.session.add(backend.AvatarImage(
                    filename=f'{uid}.webp', uid=uid, data=b'x'))
                self.write('avatars', f'{uid}.webp')
            db.session.add(backend.DriverVerification(
                id='check-1', driver_id=DRIVER, document_type='passport',
                document_image_key='doc.jpg', selfie_image_key='selfie.jpg',
                status='approved', idempotency_key='one',
            ))
            for name in ('doc.jpg', 'selfie.jpg'):
                with open(os.path.join(self.storage, name), 'wb') as file:
                    file.write(b'x')
            db.session.add(backend.DriverNotification(driver_id=DRIVER, message='m'))
            db.session.add(backend.VerificationSubmissionAttempt(driver_id=DRIVER))
            self.add_trip('mine', DRIVER, 'only-mine.webp')
            self.add_trip('theirs', 'driver-b', 'shared.webp')
            db.session.get(backend.Trip, 'mine').car_photo_rear = '/uploads/cars/shared.webp'
            for name in ('only-mine.webp', 'shared.webp', 'left-over.webp'):
                db.session.add(backend.CarImage(filename=name, data=b'x'))
                self.write('cars', name)
            db.session.commit()

    def tearDown(self):
        with backend.app.app_context():
            backend.db.session.remove()

    def write(self, folder, name):
        os.makedirs(os.path.join(self.uploads, folder), exist_ok=True)
        with open(os.path.join(self.uploads, folder, name), 'wb') as file:
            file.write(b'x')

    @staticmethod
    def add_trip(trip_id, uid, photo, **values):
        backend.db.session.add(backend.Trip(
            id=trip_id, driver_id=uid, owner_uid=uid, from_location='A',
            to_location='B', price=10, departure_time='2030-01-01T10:00:00',
            car_photo_front=f'/uploads/cars/{photo}',
            **{'available_seats': 2, **values},
        ))

    def add_booking(self, booking_id, uid, trip='theirs', status='approved', **values):
        with backend.app.app_context():
            backend.db.session.add(backend.Booking(
                id=booking_id, trip_id=trip, driver_id='driver-b',
                passenger_uid=uid, passenger_name='Ali', passenger_phone='900000001',
                status=status, requested_seats=2, **values,
            ))
            backend.db.session.commit()

    def change_trip(self, **values):
        with backend.app.app_context():
            trip = backend.db.session.get(backend.Trip, 'theirs')
            for name, value in values.items():
                setattr(trip, name, value)
            backend.db.session.commit()

    def delete(self, uid, caller=None):
        return self.client.delete(
            f'/api/users/{uid}',
            headers={'Authorization': f'Bearer {caller or uid}'},
        )

    def get(self, model, key):
        with backend.app.app_context():
            return backend.db.session.get(model, key)

    def test_only_the_owner_can_delete_an_account(self):
        self.assertEqual(self.client.delete(f'/api/users/{PASSENGER}').status_code, 401)
        self.assertEqual(self.delete(PASSENGER, caller=OTHER).status_code, 403)
        self.assertIsNotNone(self.get(backend.UserProfile, PASSENGER))
        self.firebase.assert_not_called()

    def test_a_driver_is_removed_completely(self):
        self.add_booking('b1', PASSENGER, trip='mine', status='pending')
        with backend.app.app_context():
            backend.db.session.add(backend.Earning(
                trip_id='old', driver_id=DRIVER, owner_uid=DRIVER, amount=5))
            backend.db.session.add(backend.Review(
                trip_id='old', booking_id='old', driver_id=DRIVER,
                passenger_phone='1', rating=5))
            booking = backend.db.session.get(backend.Booking, 'b1')
            booking.driver_id, booking.driver_message = DRIVER, 'My number is 1'
            backend.db.session.commit()

        response = self.delete(DRIVER)

        self.assertEqual(response.status_code, 200, response.get_json())
        self.assertEqual(
            response.get_json(), {'ok': True, 'firebase_user_deleted': True})
        with backend.app.app_context():
            for model, column in (
                (backend.DriverVerification, 'driver_id'),
                (backend.DriverNotification, 'driver_id'),
                (backend.VerificationSubmissionAttempt, 'driver_id'),
                (backend.Review, 'driver_id'), (backend.Booking, 'driver_id'),
                (backend.Earning, 'owner_uid'), (backend.Trip, 'owner_uid'),
                (backend.UserProfile, 'uid'), (backend.AvatarImage, 'uid'),
            ):
                self.assertEqual(
                    model.query.filter_by(**{column: DRIVER}).count(), 0, model)
            # The waiting passenger is told, without the driver's data.
            booking = backend.db.session.get(backend.Booking, 'b1')
            self.assertEqual(booking.status, 'rejected')
            self.assertEqual(booking.driver_message, '')
            cars = {name for (name,) in backend.db.session.query(backend.CarImage.filename)}
        self.assertEqual(cars, {'shared.webp'})
        self.assertEqual(os.listdir(os.path.join(self.uploads, 'cars')), ['shared.webp'])
        self.assertEqual(os.listdir(self.storage), [])
        self.assertNotIn(f'{DRIVER}.webp', os.listdir(os.path.join(self.uploads, 'avatars')))
        self.assertIn(PASSENGER, self.pushes)
        self.firebase.assert_called_once_with(DRIVER)

    def test_other_accounts_are_left_alone(self):
        self.add_booking('b1', OTHER)
        self.assertEqual(self.delete(PASSENGER).status_code, 200)
        self.assertIsNotNone(self.get(backend.UserProfile, OTHER))
        self.assertIsNotNone(self.get(backend.AvatarImage, f'{OTHER}.webp'))
        self.assertEqual(self.get(backend.Booking, 'b1').passenger_name, 'Ali')
        self.assertIsNotNone(self.get(backend.Trip, 'mine'))

    def test_a_passengers_seats_are_given_back(self):
        self.change_trip(available_seats=0, status='booked')
        self.add_booking('b1', PASSENGER)
        self.assertEqual(self.delete(PASSENGER).status_code, 200)
        self.assertIsNone(self.get(backend.Booking, 'b1'))
        trip = self.get(backend.Trip, 'theirs')
        self.assertEqual((trip.available_seats, trip.status), (2, 'active'))
        self.assertEqual(self.pushes, ['driver-b'])

    def test_a_request_without_an_answer_gives_back_no_seats(self):
        self.add_booking('b1', PASSENGER, status='pending')
        self.delete(PASSENGER)
        self.assertIsNone(self.get(backend.Booking, 'b1'))
        self.assertEqual(self.get(backend.Trip, 'theirs').available_seats, 2)

    def test_a_running_trip_keeps_the_seat_but_not_the_name(self):
        self.change_trip(available_seats=0, started_at=backend.datetime.utcnow())
        self.add_booking('b1', PASSENGER)
        self.delete(PASSENGER)
        booking = self.get(backend.Booking, 'b1')
        self.assertEqual((booking.status, booking.requested_seats), ('approved', 2))
        self.assertEqual(
            (booking.passenger_uid, booking.passenger_name, booking.passenger_phone),
            (None, '', ''))
        self.assertEqual(self.get(backend.Trip, 'theirs').available_seats, 0)

    def test_old_bookings_without_an_account_lose_the_name_and_phone(self):
        with backend.app.app_context():
            for booking_id, phone in (('old', '+992900000001'), ('else', '900000009')):
                backend.db.session.add(backend.Booking(
                    id=booking_id, trip_id='gone', driver_id='driver-b',
                    passenger_name='Ali', passenger_phone=phone))
            backend.db.session.commit()
        self.delete(PASSENGER)
        old = self.get(backend.Booking, 'old')
        self.assertEqual((old.passenger_name, old.passenger_phone), ('', ''))
        self.assertEqual(self.get(backend.Booking, 'else').passenger_name, 'Ali')

    def test_reviews_written_by_the_passenger_are_removed(self):
        self.change_trip(status='completed')
        self.add_booking('b1', PASSENGER)
        with backend.app.app_context():
            backend.db.session.add(backend.Review(
                id='r1', trip_id='theirs', booking_id='b1', driver_id='driver-b',
                passenger_phone='900000001', rating=5, text='Good'))
            backend.db.session.commit()
        self.delete(PASSENGER)
        self.assertIsNone(self.get(backend.Review, 'r1'))
        self.assertIsNone(self.get(backend.Booking, 'b1'))

    def test_nothing_is_lost_when_the_document_storage_is_down(self):
        broken = mock.Mock()
        broken.delete.side_effect = OSError('down')
        with mock.patch.object(backend, '_verification_storage', lambda: broken):
            self.assertEqual(self.delete(DRIVER).status_code, 503)
        self.assertIsNotNone(self.get(backend.UserProfile, DRIVER))
        self.assertIsNotNone(self.get(backend.DriverVerification, 'check-1'))
        self.firebase.assert_not_called()
        self.assertEqual(self.delete(DRIVER).status_code, 200)

    def test_the_app_is_told_when_the_sign_in_account_is_still_there(self):
        self.firebase.return_value = False
        self.assertEqual(
            self.delete(PASSENGER).get_json(),
            {'ok': True, 'firebase_user_deleted': False})

    def test_deleting_again_is_harmless(self):
        self.delete(PASSENGER)
        self.assertEqual(self.delete(PASSENGER).status_code, 200)

    # --- the public page ---

    def page(self, **settings):
        with mock.patch.dict(os.environ, settings):
            for name in ('FIREBASE_WEB_API_KEY', 'SUPPORT_EMAIL'):
                if name not in settings:
                    os.environ.pop(name, None)
            response = self.client.get('/delete-account')
        self.assertEqual(response.status_code, 200)
        return response.get_data(as_text=True)

    def test_the_page_names_the_app_and_works_without_a_login(self):
        page = self.page()
        self.assertIn('InterTaxi', page)
        self.assertIn('Нест кардани ҳисоб', page)
        self.assertIn('Delete your account', page)
        self.assertNotIn('id="sign-in"', page)
        self.assertNotIn('mailto:', page)

    def test_the_page_offers_sign_in_and_email_once_configured(self):
        page = self.page(
            FIREBASE_WEB_API_KEY='web-key</script>', SUPPORT_EMAIL='help@example.com')
        self.assertIn('id="sign-in"', page)
        self.assertIn('mailto:help@example.com', page)
        self.assertNotIn('web-key</script>', page)


class DeleteFirebaseUserTests(unittest.TestCase):
    def test_without_a_service_account_it_reports_failure(self):
        with mock.patch.dict(os.environ, {'FIREBASE_SERVICE_ACCOUNT_JSON': ''}):
            self.assertFalse(backend._delete_firebase_user('nobody'))

    def test_a_missing_user_counts_as_deleted(self):
        from firebase_admin import auth
        with mock.patch.object(backend, '_firebase_admin_ready', lambda: True), \
                mock.patch.object(auth, 'delete_user') as delete_user:
            self.assertTrue(backend._delete_firebase_user('someone'))
            delete_user.side_effect = auth.UserNotFoundError('gone')
            self.assertTrue(backend._delete_firebase_user('someone'))
            delete_user.side_effect = RuntimeError('offline')
            self.assertFalse(backend._delete_firebase_user('someone'))


if __name__ == '__main__':
    unittest.main()
