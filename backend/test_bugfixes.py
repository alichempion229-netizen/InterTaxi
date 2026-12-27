"""Car photos survive a restart, passengers hear about cancelled trips, and
unauthenticated clients cannot take seats."""

import io
import shutil
import tempfile
import unittest
from datetime import datetime, timedelta, timezone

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

    # --- "Clear messages" ---

    def book(self, uid='passenger-a', phone='900000001', seats=1):
        response = self.client.post(
            '/api/bookings', headers=self.headers(uid),
            json={
                'trip_id': 'trip-1', 'passenger_phone': phone,
                'passenger_name': 'Ali', 'requested_seats': seats,
            },
        )
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()['booking']['id']

    def decide(self, booking_id, decision='approved'):
        response = self.client.post(
            f'/api/bookings/{booking_id}/decision',
            headers=self.headers(DRIVER), json={'decision': decision},
        )
        self.assertEqual(response.status_code, 200, response.get_json())

    def listed(self, uid, query):
        response = self.client.get(f'/api/bookings?{query}', headers=self.headers(uid))
        self.assertEqual(response.status_code, 200, response.get_json())
        return [item['id'] for item in response.get_json()['bookings']]

    def clear(self, uid, query):
        response = self.client.delete(
            f'/api/bookings?{query}', headers=self.headers(uid),
        )
        self.assertEqual(response.status_code, 200, response.get_json())

    def test_driver_clearing_messages_keeps_the_bookings(self):
        booking = self.book(seats=2)
        self.decide(booking)
        self.clear(DRIVER, 'driver_id=me')

        self.assertEqual(self.listed(DRIVER, 'driver_id=me'), [])
        self.assertEqual(
            self.listed('passenger-a', 'passenger_phone=900000001'), [booking],
        )
        with backend.app.app_context():
            self.assertEqual(
                backend.db.session.get(backend.Booking, booking).status, 'approved',
            )

    def test_passenger_clearing_messages_keeps_the_bookings(self):
        booking = self.book()
        self.decide(booking)
        self.clear('passenger-a', 'passenger_phone=900000001')

        self.assertEqual(self.listed('passenger-a', 'passenger_phone=900000001'), [])
        self.assertEqual(self.listed(DRIVER, 'driver_id=me'), [booking])

    def test_a_request_without_an_answer_stays_on_the_driver_page(self):
        booking = self.book()
        self.clear(DRIVER, 'driver_id=me')
        self.assertEqual(self.listed(DRIVER, 'driver_id=me'), [booking])

    def test_news_brings_a_cleared_booking_back_to_the_passenger(self):
        query = 'passenger_phone=900000001'
        booking = self.book()
        self.clear('passenger-a', query)
        self.decide(booking)
        self.assertEqual(self.listed('passenger-a', query), [booking])

        self.clear('passenger-a', query)
        self.client.post(
            f'/api/bookings/{booking}/message',
            headers=self.headers(DRIVER), json={'message': 'Salom'},
        )
        self.assertEqual(self.listed('passenger-a', query), [booking])

        self.clear('passenger-a', query)
        self.client.delete('/api/trips/trip-1', headers=self.headers(DRIVER))
        self.assertEqual(self.listed('passenger-a', query), [booking])

    def test_an_old_bookings_table_gets_the_hidden_columns(self):
        names = ('hidden_for_driver', 'hidden_for_passenger')
        with backend.app.app_context():
            for name in names:
                backend.db.session.execute(
                    backend.text(f'ALTER TABLE bookings DROP COLUMN {name}')
                )
            backend.db.session.commit()
        backend.create_tables()
        with backend.app.app_context():
            columns = {
                column['name'] for column in
                backend.inspect(backend.db.engine).get_columns('bookings')
            }
        self.assertLessEqual(set(names), columns)

    # --- driver earnings ---

    def finish_trip(self):
        self.client.post('/api/trips/trip-1/start', headers=self.headers(DRIVER))
        response = self.client.post(
            '/api/trips/trip-1/complete', headers=self.headers(DRIVER),
        )
        self.assertEqual(response.status_code, 200, response.get_json())
        return response.get_json()

    def earnings(self):
        return self.client.get(
            '/api/earnings?period=all', headers=self.headers(DRIVER),
        ).get_json()

    def test_earnings_count_only_approved_seats(self):
        with backend.app.app_context():
            trip = backend.db.session.get(backend.Trip, 'trip-1')
            trip.price, trip.available_seats = 100, 6
            backend.db.session.commit()
        self.decide(self.book(seats=3))
        self.decide(self.book('passenger-b', '900000002', seats=2), 'rejected')
        self.book('passenger-c', '900000003', seats=1)  # never answered

        done = self.finish_trip()
        self.assertEqual((done['seats'], done['amount'], done['earnings']), (3, 300, 300))
        earned = self.earnings()
        self.assertEqual(earned['total'], 300)
        self.assertEqual(earned['trips'][0]['seats'], 3)

    def test_an_empty_trip_earns_nothing(self):
        self.assertEqual(self.finish_trip()['amount'], 0)
        self.assertEqual(self.earnings()['total'], 0)

    def test_clearing_messages_does_not_change_earnings(self):
        self.decide(self.book(seats=2))
        self.clear(DRIVER, 'driver_id=me')
        self.assertEqual(self.finish_trip()['amount'], 20)

    # --- past trips ---

    def add_trips(self):
        """Trips one minute before and one hour after now, in Tajikistan time."""
        now = datetime.now(timezone(timedelta(hours=5)))
        times = {
            'past': (now - timedelta(minutes=1)).replace(tzinfo=None).isoformat(),
            'future': (now + timedelta(hours=1)).replace(tzinfo=None).isoformat(),
            'past-utc': (now - timedelta(minutes=1)).astimezone(
                timezone.utc).isoformat().replace('+00:00', 'Z'),
            'unreadable': 'soon',
        }
        with backend.app.app_context():
            backend.Trip.query.delete()
            for trip_id, departure in times.items():
                backend.db.session.add(backend.Trip(
                    id=trip_id, driver_id=DRIVER, owner_uid=DRIVER,
                    from_location='A', to_location='B', price=10,
                    available_seats=3, departure_time=departure,
                ))
            backend.db.session.commit()

    def test_a_search_leaves_out_trips_that_have_left(self):
        self.add_trips()
        for path in ('/api/trips/search?from=A&to=B', '/api/trips?from=A&to=B'):
            trips = self.client.get(path).get_json()['trips']
            self.assertEqual(
                {trip['id'] for trip in trips}, {'future', 'unreadable'}, path,
            )

    def test_the_full_list_keeps_them_so_a_driver_can_end_the_trip(self):
        self.add_trips()
        trips = self.client.get('/api/trips').get_json()['trips']
        self.assertEqual(len(trips), 4)

    def test_socket_lists_leave_out_trips_that_have_left(self):
        self.add_trips()
        socket = backend.socketio.test_client(backend.app)
        self.addCleanup(socket.disconnect)
        socket.emit('get_trips', {'from': 'A', 'to': 'B'})
        lists = [
            event['args'][0]['trips'] for event in socket.get_received()
            if event['name'] == 'trips_list'
        ]
        self.assertEqual(len(lists), 2)
        for trips in lists:
            self.assertEqual({trip['id'] for trip in trips}, {'future', 'unreadable'})

    # --- ride requests ---

    def request_ride(self, payload):
        driver = backend.socketio.test_client(backend.app, auth={'token': DRIVER})
        sender = backend.socketio.test_client(backend.app)
        self.addCleanup(driver.disconnect)
        self.addCleanup(sender.disconnect)
        driver.get_received()
        sender.get_received()
        sender.emit('new_order', payload)
        orders = [e['args'][0] for e in driver.get_received() if e['name'] == 'new_order']
        errors = [e['args'][0] for e in sender.get_received() if e['name'] == 'error']
        return orders, errors

    def reject_token(self, token):
        raise ValueError('bad token')

    def test_a_ride_request_without_a_login_is_refused(self):
        orders, errors = self.request_ride({'from': 'A'})
        self.assertEqual(orders, [])
        self.assertEqual(errors[0]['code'], 'AUTH_REQUIRED')

    def test_a_ride_request_with_a_bad_token_is_refused(self):
        verifier = backend._firebase_uid_for_token
        backend._firebase_uid_for_token = lambda token: (
            verifier(token) if token == DRIVER else self.reject_token(token)
        )
        orders, errors = self.request_ride({'from': 'A', 'token': 'forged'})
        self.assertEqual(orders, [])
        self.assertEqual(errors[0]['code'], 'AUTH_REQUIRED')

    def test_a_signed_in_ride_request_reaches_drivers_without_its_token(self):
        orders, _ = self.request_ride({
            'from': 'A', 'token': 'passenger-a', 'passenger_uid': 'somebody-else',
        })
        self.assertEqual(len(orders), 1)
        self.assertEqual(orders[0]['passenger_uid'], 'passenger-a')
        self.assertNotIn('token', orders[0])


if __name__ == '__main__':
    unittest.main()
