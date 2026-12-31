"""Tests for unanswered requests, cancelling and passengers who do not come."""
import os
import sys
import tempfile
import unittest
from datetime import datetime, timedelta

_database_directory = tempfile.TemporaryDirectory(prefix="intertaxi-lifecycle-")
_database_path = os.path.join(_database_directory.name, "lifecycle.sqlite")
os.environ["DATABASE_URL"] = f"sqlite:///{_database_path.replace(os.sep, '/')}"
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import app as backend  # noqa: E402

DRIVER = "driver-a"
PASSENGER = "passenger-a"
PHONE = "992900000002"


class BookingLifecycleTest(unittest.TestCase):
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
        self.originals = (
            backend._firebase_uid_for_token, backend.send_push,
            backend._schedule_expiry,
        )
        backend._firebase_uid_for_token = lambda token: token
        self.pushes = []
        backend.send_push = lambda uid, title, body, data=None: self.pushes.append(
            (uid, title, body, data)
        )
        backend._schedule_expiry = lambda: None

    def tearDown(self):
        (backend._firebase_uid_for_token, backend.send_push,
         backend._schedule_expiry) = self.originals
        with backend.app.app_context():
            backend.db.session.remove()

    @staticmethod
    def headers(uid):
        return {"Authorization": f"Bearer {uid}"}

    def post_trip(self, departure="2099-10-08T08:00:00", seats=2):
        response = self.client.post("/api/trips", headers=self.headers(DRIVER), json={
            "from_location": "Кӯлоб", "to_location": "Душанбе",
            "departure_time": departure, "price": 100, "available_seats": seats,
        })
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["trip"]

    def book(self, trip, uid=PASSENGER, phone=PHONE):
        return self.client.post("/api/bookings", headers=self.headers(uid), json={
            "trip_id": trip["id"], "passenger_phone": phone,
        })

    def booked(self, trip, **who):
        response = self.book(trip, **who)
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["booking"]

    def decide(self, booking, decision="approved"):
        return self.client.post(
            f"/api/bookings/{booking['id']}/decision",
            headers=self.headers(DRIVER), json={"decision": decision},
        )

    def cancel(self, booking, uid=PASSENGER, reason="plans"):
        return self.client.post(
            f"/api/bookings/{booking['id']}/cancel",
            headers=self.headers(uid), json={"reason": reason},
        )

    def no_show(self, booking, uid=DRIVER, value=True):
        return self.client.post(
            f"/api/bookings/{booking['id']}/no-show",
            headers=self.headers(uid), json={"no_show": value},
        )

    def mine(self):
        return self.client.get(
            f"/api/bookings?passenger_phone={PHONE}", headers=self.headers(PASSENGER)
        ).get_json()["bookings"]

    def driver_bookings(self):
        return self.client.get(
            "/api/bookings?driver_id=x", headers=self.headers(DRIVER)
        ).get_json()["bookings"]

    def trip_row(self, trip_id):
        with backend.app.app_context():
            row = backend.db.session.get(backend.Trip, trip_id)
            return row.available_seats, row.status

    def age(self, booking, minutes):
        with backend.app.app_context():
            row = backend.db.session.get(backend.Booking, booking["id"])
            row.created_at = datetime.utcnow() - timedelta(minutes=minutes)
            backend.db.session.commit()

    def depart(self, trip_id):
        with backend.app.app_context():
            row = backend.db.session.get(backend.Trip, trip_id)
            row.departure_time = "2020-01-01T08:00:00"
            backend.db.session.commit()

    # --- unanswered requests ---

    def test_a_request_without_answer_closes_after_15_minutes(self):
        trip = self.post_trip()
        booking = self.booked(trip)
        self.age(booking, 14)
        self.assertEqual(self.mine()[0]["status"], "pending")
        self.age(booking, 16)
        self.pushes.clear()
        [seen] = self.mine()
        self.assertEqual(
            (seen["status"], seen["decision_message"], seen["driver_phone"]),
            ("rejected", backend.EXPIRED_TEXT, ""),
        )
        self.assertEqual([push[0] for push in self.pushes], [PASSENGER])
        self.mine()
        self.assertEqual(len(self.pushes), 1)

    def test_an_expired_request_cannot_be_approved_and_can_be_sent_again(self):
        trip = self.post_trip(seats=1)
        booking = self.booked(trip)
        self.age(booking, 16)
        self.assertEqual(self.decide(booking).status_code, 409)
        self.assertEqual(self.trip_row(trip["id"]), (1, "active"))
        self.booked(trip)

    def test_an_expired_request_frees_the_seat_for_others(self):
        trip = self.post_trip(seats=1)
        self.age(self.booked(trip), 16)
        self.booked(trip, uid="passenger-b", phone="992900000003")

    def test_an_answered_request_never_expires(self):
        trip = self.post_trip()
        booking = self.booked(trip)
        self.assertEqual(self.decide(booking).status_code, 200)
        self.age(booking, 60)
        self.assertEqual(self.mine()[0]["status"], "approved")

    # --- cancelling ---

    def test_cancelling_an_approved_booking_gives_the_seat_back(self):
        trip = self.post_trip(seats=1)
        booking = self.booked(trip)
        self.decide(booking)
        self.assertEqual(self.trip_row(trip["id"]), (0, "booked"))
        self.pushes.clear()
        response = self.cancel(booking)
        self.assertEqual(response.status_code, 200, response.get_json())
        self.assertEqual(self.trip_row(trip["id"]), (1, "active"))
        self.assertEqual([push[0] for push in self.pushes], [DRIVER])
        [seen] = self.driver_bookings()
        self.assertEqual((seen["status"], seen["cancel_reason"]), ("cancelled", "plans"))
        self.assertEqual(self.cancel(booking).status_code, 409)
        self.assertEqual(self.trip_row(trip["id"]), (1, "active"))
        self.booked(trip)

    def test_only_the_owner_cancels_with_a_known_reason(self):
        booking = self.booked(self.post_trip())
        self.assertEqual(self.cancel(booking, uid="stranger").status_code, 404)
        self.assertEqual(self.cancel(booking, reason="???").status_code, 400)

    def test_an_approved_seat_cannot_be_cancelled_after_departure(self):
        trip = self.post_trip()
        booking = self.booked(trip)
        self.decide(booking)
        self.depart(trip["id"])
        self.assertEqual(self.cancel(booking).status_code, 409)

    def test_booking_and_cancelling_again_and_again_is_limited(self):
        trip = self.post_trip()
        for _ in range(3):
            self.cancel(self.booked(trip))
        self.assertEqual(self.book(trip).status_code, 409)

    # --- did not come ---

    def test_no_show_only_after_departure_by_the_owner(self):
        trip = self.post_trip()
        booking = self.booked(trip)
        self.assertEqual(self.no_show(booking).status_code, 409)
        self.decide(booking)
        self.assertEqual(self.no_show(booking).status_code, 409)
        self.depart(trip["id"])
        self.assertEqual(self.no_show(booking, uid="driver-b").status_code, 403)
        self.assertEqual(self.no_show(booking, value="yes").status_code, 400)
        self.assertEqual(self.no_show(booking).status_code, 200)
        self.assertTrue(self.mine()[0]["no_show"])

    def test_later_drivers_see_the_count_and_a_mistake_can_be_undone(self):
        first = self.post_trip()
        booking = self.booked(first)
        self.decide(booking)
        self.depart(first["id"])
        self.no_show(booking)
        later = self.booked(self.post_trip())
        seen = {item["id"]: item for item in self.driver_bookings()}
        self.assertEqual(seen[later["id"]]["passenger_no_shows"], 1)
        self.assertNotIn("passenger_no_shows", self.mine()[0])
        self.no_show(booking, value=False)
        seen = {item["id"]: item for item in self.driver_bookings()}
        self.assertEqual(seen[later["id"]]["passenger_no_shows"], 0)

    def test_a_no_show_pays_nothing_and_cannot_review(self):
        trip = self.post_trip()
        booking = self.booked(trip)
        self.decide(booking)
        for action in ("start",):
            self.client.post(
                f"/api/trips/{trip['id']}/{action}", headers=self.headers(DRIVER)
            )
        self.assertEqual(self.no_show(booking).status_code, 200)
        result = self.client.post(
            f"/api/trips/{trip['id']}/complete", headers=self.headers(DRIVER)
        ).get_json()
        self.assertEqual((result["amount"], result["seats"]), (0, 0))
        review = self.client.post(
            "/api/reviews", headers=self.headers(PASSENGER),
            json={"booking_id": booking["id"], "rating": 1},
        )
        self.assertEqual(review.status_code, 409)

    def test_old_tables_get_the_columns(self):
        with backend.app.app_context():
            for column in ("cancel_reason", "no_show"):
                backend.db.session.execute(
                    backend.text(f"ALTER TABLE bookings DROP COLUMN {column}")
                )
            backend.db.session.commit()
        backend.create_tables()
        self.booked(self.post_trip())


if __name__ == "__main__":
    unittest.main()
