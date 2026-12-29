"""Tests for seat safety, hidden driver phones, ratings and route alerts."""
import os
import sys
import tempfile
import unittest

_database_directory = tempfile.TemporaryDirectory(prefix="intertaxi-alerts-")
_database_path = os.path.join(_database_directory.name, "alerts.sqlite")
os.environ["DATABASE_URL"] = f"sqlite:///{_database_path.replace(os.sep, '/')}"
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import app as backend  # noqa: E402

DRIVER = "driver-a"
PASSENGER = "passenger-a"
STRANGER = "passenger-b"
PHONE = "992900000002"
DRIVER_PHONE = "992900000001"
ROUTE = {"from_location": "Кӯлоб", "to_location": "Душанбе"}


class TripPrivacyAndAlertsTest(unittest.TestCase):
    def setUp(self):
        with backend.app.app_context():
            backend.db.drop_all()
            backend.db.create_all()
            backend.db.session.add(backend.DriverVerification(
                driver_id=DRIVER,
                document_type="passport",
                document_image_key="test-document.jpg",
                selfie_image_key="test-selfie.jpg",
                status="approved",
                idempotency_key="approved-driver-a",
            ))
            backend.db.session.commit()
        self.client = backend.app.test_client()
        self.original_verifier = backend._firebase_uid_for_token
        self.original_push = backend.send_push
        backend._firebase_uid_for_token = lambda token: token
        self.pushes = []
        backend.send_push = lambda uid, title, body, data=None: self.pushes.append(
            (uid, title, body, data)
        )

    def tearDown(self):
        backend._firebase_uid_for_token = self.original_verifier
        backend.send_push = self.original_push
        with backend.app.app_context():
            backend.db.session.remove()

    @staticmethod
    def headers(uid):
        return {"Authorization": f"Bearer {uid}"}

    def post_trip(self, **changes):
        response = self.client.post("/api/trips", headers=self.headers(DRIVER), json={
            "driver_name": "Test Driver",
            "driver_phone": DRIVER_PHONE,
            "departure_time": "2099-10-08T08:00:00",
            "price": 100,
            "available_seats": 2,
            **ROUTE,
            **changes,
        })
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["trip"]

    def book(self, trip, uid=PASSENGER):
        response = self.client.post("/api/bookings", headers=self.headers(uid), json={
            "trip_id": trip["id"],
            "passenger_name": "Test Passenger",
            "passenger_phone": PHONE,
        })
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["booking"]

    def decide(self, booking, decision):
        response = self.client.post(
            f"/api/bookings/{booking['id']}/decision",
            headers=self.headers(DRIVER), json={"decision": decision},
        )
        self.assertEqual(response.status_code, 200, response.get_json())
        return response.get_json()

    def passenger_bookings(self):
        return self.client.get(
            f"/api/bookings?passenger_phone={PHONE}", headers=self.headers(PASSENGER)
        ).get_json()["bookings"]

    def subscribe(self, uid=PASSENGER, **changes):
        return self.client.post(
            "/api/route-alerts",
            headers=self.headers(uid) if uid else {},
            json={**ROUTE, **changes},
        )

    def alerts_sent(self):
        return [push for push in self.pushes if push[3]["event"] == "route_alert"]

    # --- seats ---

    def test_old_book_address_cannot_take_seats_without_a_booking(self):
        trip = self.post_trip()
        for _ in range(3):
            self.client.post(
                f"/api/trips/{trip['id']}/book", headers=self.headers(STRANGER)
            )
        with backend.app.app_context():
            saved = backend.db.session.get(backend.Trip, trip["id"])
            self.assertEqual((saved.available_seats, saved.status), (2, "active"))

    def test_old_book_address_creates_a_normal_booking(self):
        trip = self.post_trip()
        response = self.client.post(
            f"/api/trips/{trip['id']}/book", headers=self.headers(PASSENGER),
            json={"passenger_phone": PHONE},
        )
        self.assertEqual(response.status_code, 201, response.get_json())
        self.assertEqual(self.passenger_bookings()[0]["status"], "pending")

    # --- driver phone ---

    def test_public_lists_hide_the_driver_phone(self):
        self.post_trip()
        for headers in ({}, self.headers(STRANGER), {"Authorization": "Bearer "}):
            trips = self.client.get("/api/trips", headers=headers).get_json()["trips"]
            self.assertEqual(trips[0]["driver_phone"], "")
        search = self.client.get("/api/trips/search").get_json()["trips"]
        self.assertEqual(search[0]["driver_phone"], "")
        self.assertNotIn(DRIVER_PHONE, self.client.get("/").get_data(as_text=True))

    def test_the_driver_still_sees_the_own_phone(self):
        self.assertEqual(self.post_trip()["driver_phone"], DRIVER_PHONE)
        trips = self.client.get(
            "/api/trips", headers=self.headers(DRIVER)
        ).get_json()["trips"]
        self.assertEqual(trips[0]["driver_phone"], DRIVER_PHONE)

    def test_passenger_gets_the_phone_after_booking(self):
        booking = self.book(self.post_trip())
        self.assertEqual(booking["driver_phone"], DRIVER_PHONE)
        self.assertEqual(self.passenger_bookings()[0]["driver_phone"], DRIVER_PHONE)
        self.decide(booking, "approved")
        self.assertEqual(self.passenger_bookings()[0]["driver_phone"], DRIVER_PHONE)

    def test_rejected_passenger_never_gets_the_phone(self):
        booking = self.book(self.post_trip())
        self.decide(booking, "rejected")
        self.assertEqual(self.passenger_bookings()[0]["driver_phone"], "")

    # --- rating ---

    def test_trip_carries_the_driver_rating(self):
        trip = self.post_trip()
        self.assertEqual((trip["driver_rating"], trip["driver_rating_count"]), (0, 0))
        with backend.app.app_context():
            for number, rating in enumerate((5, 4, 4)):
                backend.db.session.add(backend.Review(
                    trip_id="old", booking_id=f"old-{number}", driver_id=DRIVER,
                    passenger_phone=PHONE, rating=rating,
                ))
            backend.db.session.commit()
        trip = self.client.get("/api/trips").get_json()["trips"][0]
        self.assertEqual((trip["driver_rating"], trip["driver_rating_count"]), (4.3, 3))
        booking = self.book(trip)
        self.assertEqual(booking["driver_rating"], 4.3)

    # --- route alerts ---

    def test_route_alert_needs_login_and_two_places(self):
        self.assertEqual(self.subscribe(uid=None).status_code, 401)
        self.assertEqual(self.subscribe(to_location=" ").status_code, 400)

    def test_new_trip_notifies_once(self):
        self.assertEqual(self.subscribe().status_code, 201)
        self.assertEqual(self.subscribe().status_code, 201)
        self.post_trip()
        self.post_trip()
        self.assertEqual([push[0] for push in self.alerts_sent()], [PASSENGER])

    def test_other_routes_do_not_notify(self):
        self.subscribe()
        self.post_trip(from_location="Душанбе", to_location="Кӯлоб")
        self.assertEqual(self.alerts_sent(), [])

    def test_departed_trip_does_not_use_up_the_alert(self):
        self.subscribe()
        self.post_trip(departure_time="2000-01-01T08:00:00")
        self.assertEqual(self.alerts_sent(), [])
        self.post_trip()
        self.assertEqual(len(self.alerts_sent()), 1)

    def test_a_person_can_wait_for_ten_routes_at_most(self):
        for number in range(10):
            self.assertEqual(self.subscribe(to_location=f"Ҷой {number}").status_code, 201)
        self.assertEqual(self.subscribe(to_location="Ҷой 10").status_code, 409)

    def test_deleting_the_account_removes_the_alerts(self):
        self.subscribe()
        response = self.client.delete(
            f"/api/users/{PASSENGER}", headers=self.headers(PASSENGER)
        )
        self.assertEqual(response.status_code, 200, response.get_json())
        with backend.app.app_context():
            self.assertEqual(backend.RouteAlert.query.count(), 0)


if __name__ == "__main__":
    unittest.main()
