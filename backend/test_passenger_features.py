"""Tests for reviews, driver messages, passenger rooms and booking privacy."""
import re
import os
import sys
import tempfile
import unittest

_database_directory = tempfile.TemporaryDirectory(prefix="intertaxi-passenger-")
_database_path = os.path.join(_database_directory.name, "passenger.sqlite")
os.environ["DATABASE_URL"] = f"sqlite:///{_database_path.replace(os.sep, '/')}"
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import app as backend  # noqa: E402

DRIVER = "driver-a"
PASSENGER = "passenger-a"
STRANGER = "passenger-b"
PHONE = "992900000002"
DRIVER_PHONE = "992900000001"


class PassengerFeaturesTest(unittest.TestCase):
    def setUp(self):
        with backend.app.app_context():
            backend.db.drop_all()
            backend.db.create_all()
            for uid in (DRIVER, "driver-b"):
                backend.db.session.add(backend.DriverVerification(
                    driver_id=uid,
                    document_type="passport",
                    document_image_key="test-document.jpg",
                    selfie_image_key="test-selfie.jpg",
                    status="approved",
                    idempotency_key=f"approved-{uid}",
                ))
            backend.db.session.commit()
        self.client = backend.app.test_client()
        self.original_verifier = backend._firebase_uid_for_token
        backend._firebase_uid_for_token = lambda token: token
        self.sockets = []

    def tearDown(self):
        for socket in self.sockets:
            if socket.is_connected():
                socket.disconnect()
        backend._firebase_uid_for_token = self.original_verifier
        with backend.app.app_context():
            backend.db.session.remove()

    @staticmethod
    def headers(uid):
        return {"Authorization": f"Bearer {uid}"}

    def connect(self, uid=None, query_string=None):
        socket = backend.socketio.test_client(
            backend.app,
            auth={"token": uid} if uid else None,
            query_string=query_string,
        )
        self.sockets.append(socket)
        socket.get_received()
        return socket

    @staticmethod
    def events(socket, name):
        return [
            event["args"][0] for event in socket.get_received()
            if event["name"] == name
        ]

    def create_booking(self):
        trip = self.client.post("/api/trips", headers=self.headers(DRIVER), json={
            "driver_name": "Test Driver",
            "driver_phone": DRIVER_PHONE,
            "from_location": "Kulob",
            "to_location": "Dushanbe",
            "departure_time": "2026-10-08T08:00:00",
            "price": 100,
            "available_seats": 2,
        })
        self.assertEqual(trip.status_code, 201, trip.get_json())
        booking = self.client.post(
            "/api/bookings", headers=self.headers(PASSENGER), json={
                "trip_id": trip.get_json()["trip"]["id"],
                "passenger_name": "Test Passenger",
                "passenger_phone": PHONE,
                "requested_seats": 1,
            },
        )
        self.assertEqual(booking.status_code, 201, booking.get_json())
        return booking.get_json()["booking"]

    def decide(self, booking, decision="approved"):
        response = self.client.post(
            f"/api/bookings/{booking['id']}/decision",
            headers=self.headers(DRIVER), json={"decision": decision},
        )
        self.assertEqual(response.status_code, 200, response.get_json())

    def complete(self, booking):
        for action in ("start", "complete"):
            response = self.client.post(
                f"/api/trips/{booking['trip_id']}/{action}",
                headers=self.headers(DRIVER),
            )
            self.assertEqual(response.status_code, 200, response.get_json())

    def completed_booking(self):
        booking = self.create_booking()
        self.decide(booking)
        self.complete(booking)
        return booking

    def review(self, booking, uid=PASSENGER, rating=4):
        return self.client.post(
            "/api/reviews",
            headers=self.headers(uid) if uid else {},
            json={
                "booking_id": booking["id"], "passenger_phone": PHONE,
                "rating": rating, "text": "Good trip",
            },
        )

    def passenger_bookings(self, uid=PASSENGER):
        return self.client.get(
            f"/api/bookings?passenger_phone={PHONE}",
            headers=self.headers(uid) if uid else {},
        )

    # --- booking privacy ---

    def test_passenger_bookings_require_login(self):
        self.create_booking()
        response = self.passenger_bookings(uid=None)
        self.assertEqual(response.status_code, 401, response.get_json())

    def test_knowing_a_phone_number_does_not_reveal_bookings(self):
        self.create_booking()
        response = self.passenger_bookings(uid=STRANGER)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.get_json()["bookings"], [])

    def test_passenger_booking_carries_what_family_needs(self):
        self.create_booking()

        booking = self.passenger_bookings().get_json()["bookings"][0]
        self.assertEqual(booking["driver_name"], "Test Driver")
        self.assertEqual(booking["departure_time"], "2026-10-08T08:00:00")
        for key in ("car_brand", "car_model", "car_color", "car_plate"):
            self.assertIn(key, booking)

    def test_passenger_sees_own_booking(self):
        booking = self.create_booking()
        bookings = self.passenger_bookings().get_json()["bookings"]
        self.assertEqual([item["id"] for item in bookings], [booking["id"]])

    def test_booking_decision_reaches_only_its_passenger(self):
        booking = self.create_booking()
        passenger = self.connect(PASSENGER)
        stranger = self.connect(STRANGER)
        guest = self.connect()
        self.decide(booking)
        received = self.events(passenger, "booking_decision")
        self.assertEqual([item["id"] for item in received], [booking["id"]])
        self.assertEqual(self.events(stranger, "booking_decision"), [])
        self.assertEqual(self.events(guest, "booking_decision"), [])

    # --- passenger channel ---

    def test_trip_completed_reaches_passenger(self):
        booking = self.create_booking()
        self.decide(booking)
        passenger = self.connect(PASSENGER)
        self.complete(booking)
        received = self.events(passenger, "trip_completed")
        self.assertEqual([item["booking_id"] for item in received], [booking["id"]])

    def test_claimed_phone_cannot_join_another_passengers_channel(self):
        booking = self.create_booking()
        intruder = self.connect(
            STRANGER, query_string=f"user_id={PHONE}&role=passenger"
        )
        self.decide(booking)
        self.complete(booking)
        names = {event["name"] for event in intruder.get_received()}
        self.assertFalse(names & {"booking_decision", "trip_completed"}, names)

    # --- driver messages ---

    def send_message(self, booking, uid=DRIVER, message="Hello"):
        return self.client.post(
            f"/api/bookings/{booking['id']}/message",
            headers=self.headers(uid) if uid else {}, json={"message": message},
        )

    def test_driver_message_is_saved_and_reaches_only_its_passenger(self):
        booking = self.create_booking()
        passenger = self.connect(PASSENGER)
        stranger = self.connect(STRANGER)
        response = self.send_message(booking)
        self.assertEqual(response.status_code, 200, response.get_json())
        self.assertTrue(response.get_json()["ok"])
        received = self.events(passenger, "booking_message")
        self.assertEqual([item["driver_message"] for item in received], ["Hello"])
        self.assertEqual(self.events(stranger, "booking_message"), [])
        saved = self.passenger_bookings().get_json()["bookings"][0]
        self.assertEqual(saved["driver_message"], "Hello")

    def test_driver_message_requires_the_trip_owner(self):
        booking = self.create_booking()
        self.assertEqual(self.send_message(booking, uid=None).status_code, 401)
        self.assertEqual(self.send_message(booking, uid="driver-b").status_code, 403)

    def test_empty_driver_message_is_rejected(self):
        booking = self.create_booking()
        self.assertEqual(self.send_message(booking, message="  ").status_code, 400)

    # --- reviews ---

    def test_review_is_saved_and_driver_is_notified(self):
        booking = self.completed_booking()
        driver = self.connect(DRIVER)
        stranger = self.connect(STRANGER)
        before = self.passenger_bookings().get_json()["bookings"][0]
        self.assertEqual(before["trip_status"], "completed")
        self.assertFalse(before["review_submitted"])
        response = self.review(booking)
        self.assertEqual(response.status_code, 201, response.get_json())
        self.assertTrue(response.get_json()["ok"])
        received = self.events(driver, "review_created")
        self.assertEqual(len(received), 1)
        self.assertEqual(received[0]["rating"], 4.0)
        self.assertEqual(received[0]["driver_phone"], DRIVER_PHONE)
        self.assertEqual(self.events(stranger, "review_created"), [])
        after = self.passenger_bookings().get_json()["bookings"][0]
        self.assertTrue(after["review_submitted"])

    def test_review_requires_the_booking_passenger(self):
        booking = self.completed_booking()
        self.assertEqual(self.review(booking, uid=None).status_code, 401)
        self.assertEqual(self.review(booking, uid=STRANGER).status_code, 403)

    def test_review_requires_completed_trip(self):
        booking = self.create_booking()
        self.decide(booking)
        self.assertEqual(self.review(booking).status_code, 409)

    def test_review_rating_must_be_one_to_five(self):
        booking = self.completed_booking()
        for rating in (0, 6, "bad"):
            self.assertEqual(self.review(booking, rating=rating).status_code, 400)

    def test_booking_can_be_reviewed_once(self):
        booking = self.completed_booking()
        self.assertEqual(self.review(booking).status_code, 201)
        self.assertEqual(self.review(booking).status_code, 409)

    # --- app compatibility ---

    def test_driver_can_match_live_booking_by_phone(self):
        driver = self.connect(DRIVER)
        self.create_booking()
        received = self.events(driver, "passenger_booked")
        self.assertEqual([item["driver_phone"] for item in received], [DRIVER_PHONE])

    def test_old_bookings_table_gets_message_column(self):
        with backend.app.app_context():
            backend.db.session.execute(backend.text(
                "ALTER TABLE bookings DROP COLUMN driver_message"
            ))
            backend.db.session.commit()
        backend.create_tables()
        with backend.app.app_context():
            columns = {
                column["name"]
                for column in backend.inspect(backend.db.engine).get_columns("bookings")
            }
        self.assertIn("driver_message", columns)

    # --- driver Messages page ---

    def capture_pushes(self):
        pushes = []
        original = backend.send_push
        backend.send_push = lambda user_id, title, body, data=None: (
            pushes.append((title, body))
        )
        self.addCleanup(setattr, backend, "send_push", original)
        return pushes

    def test_driver_sees_bookings_even_without_a_saved_phone(self):
        booking = self.create_booking()
        response = self.client.get(
            '/api/bookings?driver_id=', headers=self.headers(DRIVER)
        )
        self.assertEqual(response.status_code, 200, response.get_json())
        self.assertEqual(
            [item['id'] for item in response.get_json()['bookings']],
            [booking['id']],
        )

    def test_push_token_belongs_only_to_the_account_that_registered_it_last(self):
        for uid in (DRIVER, PASSENGER):
            response = self.client.post(
                f'/api/users/{uid}/push-token',
                headers=self.headers(uid), json={'token': 'same-phone'},
            )
            self.assertEqual(response.status_code, 200, response.get_json())
        with backend.app.app_context():
            model = backend.UserProfile
            owners = [p.uid for p in model.query.filter_by(push_token='same-phone')]
        self.assertEqual(owners, [PASSENGER])

    def test_booking_notifications_are_in_tajik(self):
        pushes = self.capture_pushes()
        booking = self.create_booking()
        self.decide(booking)
        self.assertEqual(len(pushes), 2)
        for title, body in pushes:
            # The passenger's own name may be written in Latin letters.
            text = f'{title} {body}'.replace('Test Passenger', '')
            self.assertIsNone(re.search('[A-Za-z]', text), text)

    def test_driver_is_told_where_the_passenger_gets_in(self):
        pushes = self.capture_pushes()
        booking = self.create_booking()
        self.assertEqual(booking['pickup'], '')
        for number, (sent, saved, text) in enumerate((
            ('station', 'station', 'Ба вокзал меояд'),
            ('home', 'home', 'Аз хона гирифтан лозим'),
            ('moon', '', None),
        )):
            with backend.app.app_context():
                backend.db.session.get(
                    backend.Trip, booking['trip_id']
                ).available_seats = 9
                backend.db.session.commit()
            response = self.client.post(
                '/api/bookings', headers=self.headers(PASSENGER), json={
                    'trip_id': booking['trip_id'],
                    'passenger_phone': f'{PHONE}{number}',
                    'requested_seats': 1, 'pickup': sent,
                },
            )
            self.assertEqual(response.status_code, 201, response.get_json())
            self.assertEqual(response.get_json()['booking']['pickup'], saved)
            body = pushes[-1][1]
            self.assertTrue(body.endswith(text or 'ҷой мехоҳад'), body)

    def test_booking_errors_are_in_tajik(self):
        booking = self.create_booking()
        self.decide(booking)
        again = self.client.post(
            f"/api/bookings/{booking['id']}/decision",
            headers=self.headers(DRIVER), json={'decision': 'approved'},
        )
        full = self.client.post(
            '/api/bookings', headers=self.headers(PASSENGER), json={
                'trip_id': booking['trip_id'], 'passenger_phone': PHONE + '1',
                'requested_seats': 9,
            },
        )
        for response in (again, full):
            error = response.get_json()['error']['message']
            self.assertIsNone(re.search('[A-Za-z]', error), error)


if __name__ == "__main__":
    unittest.main()
