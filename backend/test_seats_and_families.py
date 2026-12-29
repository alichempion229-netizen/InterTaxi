"""Tests for choosing a seat and the women and families option."""
import os
import sys
import tempfile
import unittest

_database_directory = tempfile.TemporaryDirectory(prefix="intertaxi-seats-")
_database_path = os.path.join(_database_directory.name, "seats.sqlite")
os.environ["DATABASE_URL"] = f"sqlite:///{_database_path.replace(os.sep, '/')}"
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import app as backend  # noqa: E402

DRIVER = "driver-a"


class SeatsAndFamiliesTest(unittest.TestCase):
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
        backend._firebase_uid_for_token = lambda token: token

    def tearDown(self):
        backend._firebase_uid_for_token = self.original_verifier
        with backend.app.app_context():
            backend.db.session.remove()

    @staticmethod
    def headers(uid):
        return {"Authorization": f"Bearer {uid}"}

    def post_trip(self, **changes):
        response = self.client.post("/api/trips", headers=self.headers(DRIVER), json={
            "from_location": "Кӯлоб", "to_location": "Душанбе",
            "departure_time": "2099-10-08T08:00:00",
            "price": 100, "available_seats": 3, **changes,
        })
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["trip"]

    def book(self, trip, number, **changes):
        return self.client.post(
            "/api/bookings", headers=self.headers(f"passenger-{number}"),
            json={"trip_id": trip["id"], "passenger_phone": f"99290000000{number}", **changes},
        )

    def trip(self):
        return self.client.get("/api/trips").get_json()["trips"][0]

    def decide(self, booking, decision):
        response = self.client.post(
            f"/api/bookings/{booking['id']}/decision",
            headers=self.headers(DRIVER), json={"decision": decision},
        )
        self.assertEqual(response.status_code, 200, response.get_json())

    def test_chosen_seats_are_saved_and_shown_as_taken(self):
        trip = self.post_trip()
        response = self.book(trip, 1, seats=["front", "back_left"], requested_seats=1)
        self.assertEqual(response.status_code, 201, response.get_json())
        booking = response.get_json()["booking"]
        self.assertEqual(booking["seats"], ["front", "back_left"])
        self.assertEqual(booking["requested_seats"], 2)
        saved = self.trip()
        self.assertEqual(saved["taken_seats"], ["back_left", "front"])
        self.assertEqual((saved["free_seats"], saved["seat_total"]), (1, 3))

    def test_a_taken_seat_cannot_be_booked_again(self):
        trip = self.post_trip()
        self.book(trip, 1, seats=["front"])
        response = self.book(trip, 2, seats=["front"])
        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.get_json()["error"]["message"], "Ин ҷой аллакай банд аст")

    def test_a_rejected_booking_frees_the_seat(self):
        trip = self.post_trip()
        self.decide(self.book(trip, 1, seats=["front"]).get_json()["booking"], "rejected")
        self.assertEqual(self.trip()["taken_seats"], [])
        self.assertEqual(self.book(trip, 2, seats=["front"]).status_code, 201)

    def test_seat_total_stays_after_approval(self):
        trip = self.post_trip()
        self.decide(self.book(trip, 1, seats=["front"]).get_json()["booking"], "approved")
        saved = self.trip()
        self.assertEqual((saved["available_seats"], saved["seat_total"]), (2, 3))
        self.assertEqual(saved["taken_seats"], ["front"])

    def test_unknown_or_repeated_seats_are_refused(self):
        trip = self.post_trip()
        for seats in (["driver"], ["front", "front"], "front", [1]):
            self.assertEqual(self.book(trip, 1, seats=seats).status_code, 409, seats)

    def test_older_app_books_without_seats(self):
        response = self.book(self.post_trip(), 1, requested_seats=2)
        self.assertEqual(response.status_code, 201, response.get_json())
        self.assertEqual(response.get_json()["booking"]["seats"], [])

    def test_women_and_families_is_off_unless_the_driver_sets_it(self):
        self.assertFalse(self.post_trip()["women_families"])
        self.assertTrue(self.post_trip(women_families=True)["women_families"])
        self.assertFalse(self.post_trip(women_families="false")["women_families"])

    def test_old_tables_get_the_new_columns(self):
        with backend.app.app_context():
            for table, column in (("trips", "women_families"), ("bookings", "seats")):
                backend.db.session.execute(
                    backend.text(f"ALTER TABLE {table} DROP COLUMN {column}")
                )
            backend.db.session.commit()
        backend.create_tables()
        self.assertFalse(self.post_trip()["women_families"])


if __name__ == "__main__":
    unittest.main()
