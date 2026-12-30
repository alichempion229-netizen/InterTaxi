"""Tests for parcel requests and the waiting passengers a driver sees."""
import os
import sys
import tempfile
import unittest

_database_directory = tempfile.TemporaryDirectory(prefix="intertaxi-parcels-")
_database_path = os.path.join(_database_directory.name, "parcels.sqlite")
os.environ["DATABASE_URL"] = f"sqlite:///{_database_path.replace(os.sep, '/')}"
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import app as backend  # noqa: E402

DRIVER = "driver-a"
SENDER = "passenger-a"
PHONE = "992900000002"
ROUTE = {"from_location": "Кӯлоб", "to_location": "Душанбе"}
PARCEL = {
    "description": "Ҳуҷҷатҳо", "receiver_name": "Сино",
    "receiver_phone": "992900000009", "accept_rules": True,
}


class ParcelsAndDemandTest(unittest.TestCase):
    def setUp(self):
        with backend.app.app_context():
            backend.db.drop_all()
            backend.db.create_all()
            backend.db.session.add(backend.DriverVerification(
                driver_id=DRIVER, document_type="passport",
                document_image_key="d.jpg", selfie_image_key="s.jpg",
                status="approved", idempotency_key="approved-driver-a",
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
            "departure_time": "2099-10-08T08:00:00", "price": 100,
            "available_seats": 1, "parcel_price": 30, **ROUTE, **changes,
        })
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["trip"]

    def send(self, trip, uid=SENDER, **changes):
        return self.client.post("/api/bookings", headers=self.headers(uid), json={
            "trip_id": trip["id"], "passenger_phone": PHONE,
            "parcel": {**PARCEL, **changes},
        })

    def seat(self, trip, uid=SENDER):
        return self.client.post("/api/bookings", headers=self.headers(uid), json={
            "trip_id": trip["id"], "passenger_phone": PHONE,
        })

    def act(self, trip_id, action):
        response = self.client.post(
            f"/api/trips/{trip_id}/{action}", headers=self.headers(DRIVER)
        )
        self.assertEqual(response.status_code, 200, response.get_json())
        return response.get_json()

    def decide(self, booking, decision="approved"):
        response = self.client.post(
            f"/api/bookings/{booking['id']}/decision",
            headers=self.headers(DRIVER), json={"decision": decision},
        )
        self.assertEqual(response.status_code, 200, response.get_json())
        return response.get_json()

    def wait(self, uid, **changes):
        response = self.client.post(
            "/api/route-alerts", headers=self.headers(uid), json={**ROUTE, **changes}
        )
        self.assertEqual(response.status_code, 201, response.get_json())

    def demand(self, uid=DRIVER):
        return self.client.get(
            "/api/route-demand", headers=self.headers(uid) if uid else {}
        )

    # --- parcels ---

    def test_parcel_takes_no_seat(self):
        response = self.send(self.post_trip())
        self.assertEqual(response.status_code, 201, response.get_json())
        booking = response.get_json()["booking"]
        self.assertEqual(booking["kind"], "parcel")
        self.assertEqual(booking["requested_seats"], 0)
        self.assertEqual(booking["receiver_phone"], "992900000009")
        result = self.decide(booking)
        self.assertEqual(
            (result["trip"]["available_seats"], result["trip"]["status"]), (1, "active")
        )
        self.assertIn("посылка", self.pushes[0][2].lower())

    def test_parcel_needs_a_driver_who_takes_parcels(self):
        response = self.send(self.post_trip(parcel_price=0))
        self.assertEqual(response.status_code, 409)

    def test_parcel_needs_every_field_and_the_promise(self):
        trip = self.post_trip()
        for changes in (
            {"description": " "}, {"receiver_name": ""},
            {"receiver_phone": "12"}, {"accept_rules": False},
        ):
            self.assertEqual(self.send(trip, **changes).status_code, 409, changes)

    def test_a_seat_and_a_parcel_on_one_ride_are_both_allowed(self):
        trip = self.post_trip()
        self.assertEqual(self.seat(trip).status_code, 201)
        self.assertEqual(self.send(trip).status_code, 201)
        self.assertEqual(self.send(trip).status_code, 409)

    def test_approved_parcel_is_counted_in_earnings_without_a_review(self):
        trip = self.post_trip()
        booking = self.send(trip).get_json()["booking"]
        self.decide(booking)
        self.act(trip["id"], "start")
        result = self.act(trip["id"], "complete")
        self.assertEqual((result["amount"], result["seats"]), (30, 0))
        response = self.client.post(
            "/api/reviews", headers=self.headers(SENDER),
            json={"booking_id": booking["id"], "rating": 5},
        )
        self.assertEqual(response.status_code, 409)

    def test_old_tables_get_the_parcel_columns(self):
        with backend.app.app_context():
            for table, column in (
                ("trips", "parcel_price"), ("bookings", "kind"),
                ("bookings", "parcel_description"),
                ("bookings", "receiver_name"), ("bookings", "receiver_phone"),
            ):
                backend.db.session.execute(
                    backend.text(f"ALTER TABLE {table} DROP COLUMN {column}")
                )
            backend.db.session.commit()
        backend.create_tables()
        self.assertEqual(self.send(self.post_trip()).status_code, 201)

    def test_deleting_the_sender_keeps_a_full_ride_full(self):
        trip = self.post_trip()
        parcel = self.send(trip).get_json()["booking"]
        self.decide(parcel)
        with backend.app.app_context():
            stored = backend.db.session.get(backend.Trip, trip["id"])
            stored.status, stored.available_seats = "booked", 0
            backend.db.session.commit()
            backend._delete_passenger_bookings(SENDER)
            backend.db.session.commit()
            stored = backend.db.session.get(backend.Trip, trip["id"])
            self.assertEqual((stored.status, stored.available_seats), ("booked", 0))
            self.assertEqual(backend.Booking.query.count(), 0)

    # --- waiting passengers ---

    def test_only_an_approved_driver_sees_the_demand(self):
        self.assertEqual(self.demand(uid=None).status_code, 401)
        self.assertEqual(self.demand(uid=SENDER).status_code, 403)

    def test_demand_counts_people_without_naming_them(self):
        self.wait("p1")
        self.wait("p2")
        self.wait("p2", from_location="Душанбе", to_location="Кӯлоб")
        self.wait(DRIVER)
        self.assertEqual(self.demand().get_json()["routes"], [
            {**ROUTE, "count": 2},
            {"from_location": "Душанбе", "to_location": "Кӯлоб", "count": 1},
        ])


if __name__ == "__main__":
    unittest.main()
