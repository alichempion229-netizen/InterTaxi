"""Tests for passengers a driver picks up without a booking."""
import os
import sys
import tempfile
import unittest

_database_directory = tempfile.TemporaryDirectory(prefix="intertaxi-street-")
_database_path = os.path.join(_database_directory.name, "street.sqlite")
os.environ["DATABASE_URL"] = f"sqlite:///{_database_path.replace(os.sep, '/')}"
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import app as backend  # noqa: E402

DRIVER = "driver-a"


class StreetPassengersTest(unittest.TestCase):
    def setUp(self):
        with backend.app.app_context():
            backend.db.drop_all()
            backend.db.create_all()
            for uid in (DRIVER, "driver-b"):
                backend.db.session.add(backend.DriverVerification(
                    driver_id=uid, document_type="passport",
                    document_image_key="d.jpg", selfie_image_key="s.jpg",
                    status="approved", idempotency_key=f"approved-{uid}",
                ))
            backend.db.session.commit()
        self.client = backend.app.test_client()
        self.original_verifier = backend._firebase_uid_for_token
        self.original_push = backend.send_push
        backend._firebase_uid_for_token = lambda token: token
        backend.send_push = lambda *args, **kwargs: None

    def tearDown(self):
        backend._firebase_uid_for_token = self.original_verifier
        backend.send_push = self.original_push
        with backend.app.app_context():
            backend.db.session.remove()

    @staticmethod
    def headers(uid):
        return {"Authorization": f"Bearer {uid}"}

    def post_trip(self):
        response = self.client.post("/api/trips", headers=self.headers(DRIVER), json={
            "from_location": "Кӯлоб", "to_location": "Душанбе",
            "departure_time": "2099-10-08T08:00:00", "price": 100,
            "available_seats": 2,
        })
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["trip"]

    def count(self, trip, delta, uid=DRIVER):
        return self.client.post(
            f"/api/trips/{trip['id']}/street-passengers",
            headers=self.headers(uid), json={"delta": delta},
        )

    def test_each_passenger_takes_one_seat_and_can_be_undone(self):
        trip = self.post_trip()
        first = self.count(trip, 1).get_json()["trip"]
        self.assertEqual(
            (first["available_seats"], first["street_passengers"], first["seat_total"]),
            (1, 1, 2),
        )
        full = self.count(trip, 1).get_json()["trip"]
        self.assertEqual((full["available_seats"], full["status"]), (0, "booked"))
        self.assertEqual(self.count(trip, 1).status_code, 409)
        back = self.count(trip, -1).get_json()["trip"]
        self.assertEqual((back["available_seats"], back["status"]), (1, "active"))

    def test_cannot_remove_more_than_were_added(self):
        self.assertEqual(self.count(self.post_trip(), -1).status_code, 409)

    def test_only_the_owner_counts_one_at_a_time(self):
        trip = self.post_trip()
        self.assertEqual(self.count(trip, 1, uid="driver-b").status_code, 403)
        for delta in (0, 2, "1", None, True):
            self.assertEqual(self.count(trip, delta).status_code, 400, delta)

    def test_they_are_counted_in_the_earnings(self):
        trip = self.post_trip()
        self.count(trip, 1)
        for action in ("start", "complete"):
            response = self.client.post(
                f"/api/trips/{trip['id']}/{action}", headers=self.headers(DRIVER)
            )
            self.assertEqual(response.status_code, 200, response.get_json())
        result = response.get_json()
        self.assertEqual((result["amount"], result["seats"]), (100, 1))
        self.assertEqual(self.count(trip, 1).status_code, 409)

    def test_old_tables_get_the_column(self):
        with backend.app.app_context():
            backend.db.session.execute(
                backend.text("ALTER TABLE trips DROP COLUMN street_passengers")
            )
            backend.db.session.commit()
        backend.create_tables()
        self.assertEqual(self.count(self.post_trip(), 1).status_code, 200)


if __name__ == "__main__":
    unittest.main()
