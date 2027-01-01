"""Tests for the driver reliability numbers, reports and blocking."""
import unittest

import test_passenger_features as base

backend = base.backend
DRIVER, PASSENGER, STRANGER = base.DRIVER, base.PASSENGER, base.STRANGER


class TrustTest(unittest.TestCase):
    setUp = base.PassengerFeaturesTest.setUp
    tearDown = base.PassengerFeaturesTest.tearDown
    headers = staticmethod(base.PassengerFeaturesTest.headers)
    create_booking = base.PassengerFeaturesTest.create_booking
    decide = base.PassengerFeaturesTest.decide
    complete = base.PassengerFeaturesTest.complete

    def trip(self, trip_id):
        with backend.app.app_context():
            return backend.db.session.get(backend.Trip, trip_id).to_dict()

    def new_trip(self):
        response = self.client.post("/api/trips", headers=self.headers(DRIVER), json={
            "driver_name": "Test Driver", "driver_phone": base.DRIVER_PHONE,
            "from_location": "Kulob", "to_location": "Dushanbe",
            "departure_time": "2030-01-01T08:00:00", "price": 100,
            "available_seats": 2,
        })
        return response.get_json()["trip"]

    def book(self, trip_id, uid=PASSENGER, phone=base.PHONE):
        return self.client.post("/api/bookings", headers=self.headers(uid), json={
            "trip_id": trip_id, "passenger_name": "P",
            "passenger_phone": phone, "requested_seats": 1,
        })

    def report(self, uid, **data):
        return self.client.post(
            "/api/reports", headers=self.headers(uid),
            json={"reason": "rude", **data},
        )

    def test_completed_and_cancelled_trips_are_counted(self):
        booking = self.create_booking()
        self.decide(booking)
        self.complete(booking)
        self.client.delete(
            f"/api/trips/{booking['trip_id']}", headers=self.headers(DRIVER))
        booking = self.book(self.new_trip()["id"]).get_json()["booking"]
        self.decide(booking)
        self.client.delete(
            f"/api/trips/{booking['trip_id']}", headers=self.headers(DRIVER))

        shown = self.new_trip()

        self.assertEqual(shown["driver_completed_trips"], 1)
        self.assertEqual(shown["driver_cancelled_trips"], 1)

    def test_deleting_an_empty_trip_is_not_a_cancellation(self):
        trip = self.new_trip()
        self.client.delete(f"/api/trips/{trip['id']}", headers=self.headers(DRIVER))

        self.assertEqual(self.new_trip()["driver_cancelled_trips"], 0)

    def test_a_blocked_driver_cannot_be_booked_until_unblocked(self):
        trip = self.new_trip()
        response = self.report(PASSENGER, trip_id=trip["id"], block=True)
        self.assertEqual(response.status_code, 201, response.get_json())
        self.assertEqual(self.book(trip["id"]).status_code, 409)

        block_id = response.get_json()["block_id"]
        self.client.delete(
            f"/api/blocks/{block_id}", headers=self.headers(STRANGER))
        self.assertEqual(self.book(trip["id"]).status_code, 409)
        self.client.delete(
            f"/api/blocks/{block_id}", headers=self.headers(PASSENGER))
        self.assertEqual(self.book(trip["id"]).status_code, 201)

    def test_a_driver_blocks_a_passenger_and_the_request_is_closed(self):
        booking = self.create_booking()

        response = self.report(DRIVER, booking_id=booking["id"], block=True)

        self.assertEqual(response.status_code, 201, response.get_json())
        with backend.app.app_context():
            saved = backend.db.session.get(backend.Booking, booking["id"])
            self.assertEqual(saved.status, "rejected")
        self.assertEqual(self.book(self.new_trip()["id"]).status_code, 409)

    def test_blocked_people_cannot_message_each_other(self):
        booking = self.create_booking()
        self.decide(booking)
        self.report(PASSENGER, booking_id=booking["id"], block=True)

        response = self.client.post(
            f"/api/bookings/{booking['id']}/message",
            headers=self.headers(DRIVER), json={"message": "hi"})

        self.assertEqual(response.status_code, 409)

    def test_only_the_two_sides_of_a_booking_may_report_it(self):
        booking = self.create_booking()

        self.assertEqual(
            self.report(STRANGER, booking_id=booking["id"]).status_code, 404)
        self.assertEqual(
            self.report(PASSENGER, booking_id=booking["id"],
                        reason="x").status_code, 400)
        self.assertEqual(
            self.report(DRIVER, trip_id=booking["trip_id"]).status_code, 404)

    def test_reports_are_limited_per_day(self):
        trip = self.new_trip()
        for _ in range(10):
            self.assertEqual(
                self.report(PASSENGER, trip_id=trip["id"]).status_code, 201)

        self.assertEqual(
            self.report(PASSENGER, trip_id=trip["id"]).status_code, 429)

    def test_the_admin_reads_reports(self):
        trip = self.new_trip()
        self.report(PASSENGER, trip_id=trip["id"], note="late")

        self.assertEqual(self.client.get(
            "/api/admin/reports",
            environ_base={"REMOTE_ADDR": "203.0.113.5"}).status_code, 401)
        original = backend._admin_from_request
        backend._admin_from_request = lambda: backend.AdminAccount(id="a")
        try:
            reports = self.client.get("/api/admin/reports").get_json()["reports"]
        finally:
            backend._admin_from_request = original
        self.assertEqual(reports[0]["reported_uid"], DRIVER)
        self.assertEqual(reports[0]["note"], "late")

    def test_deleting_an_account_removes_its_reports_and_blocks(self):
        trip = self.new_trip()
        self.report(PASSENGER, trip_id=trip["id"], block=True)

        self.client.delete(
            f"/api/users/{PASSENGER}", headers=self.headers(PASSENGER))

        with backend.app.app_context():
            self.assertEqual(backend.UserReport.query.count(), 0)
            self.assertEqual(backend.UserBlock.query.count(), 0)


if __name__ == "__main__":
    unittest.main()
