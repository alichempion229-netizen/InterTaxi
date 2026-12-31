"""Tests for asking a driver about something left in the car."""
import unittest

import test_booking_lifecycle as base


class LostItemTest(unittest.TestCase):
    setUp = base.BookingLifecycleTest.setUp
    tearDown = base.BookingLifecycleTest.tearDown
    headers = staticmethod(base.BookingLifecycleTest.headers)
    post_trip = base.BookingLifecycleTest.post_trip
    book = base.BookingLifecycleTest.book
    booked = base.BookingLifecycleTest.booked
    decide = base.BookingLifecycleTest.decide
    mine = base.BookingLifecycleTest.mine
    driver_bookings = base.BookingLifecycleTest.driver_bookings

    def ride(self, completed=True):
        booking = self.booked(self.post_trip())
        self.decide(booking)
        if completed:
            with base.backend.app.app_context():
                trip = base.backend.db.session.get(base.backend.Trip, booking["trip_id"])
                trip.status = "completed"
                base.backend.db.session.commit()
        self.pushes.clear()
        return booking

    def report(self, booking, uid=base.PASSENGER, text="Сумкаи сиёҳ"):
        return self.client.post(
            f"/api/bookings/{booking['id']}/lost-item",
            headers=self.headers(uid), json={"description": text},
        )

    def answer(self, booking, found=True, uid=base.DRIVER):
        return self.client.post(
            f"/api/bookings/{booking['id']}/lost-item/reply",
            headers=self.headers(uid), json={"found": found},
        )

    def test_report_reaches_the_driver_and_the_answer_returns(self):
        booking = self.ride()
        self.assertEqual(self.report(booking).status_code, 200)
        self.assertEqual(self.pushes[-1][0], base.DRIVER)
        self.assertEqual(self.driver_bookings()[0]["lost_item"], "Сумкаи сиёҳ")
        self.assertEqual(self.mine()[0]["lost_item_status"], "open")

        self.assertEqual(self.answer(booking).status_code, 200)
        self.assertEqual(self.pushes[-1][0], base.PASSENGER)
        self.assertEqual(self.mine()[0]["lost_item_status"], "found")

    def test_only_after_the_ride_once_and_by_the_right_people(self):
        early = self.ride(completed=False)
        self.assertEqual(self.report(early).status_code, 409)
        with base.backend.app.app_context():
            trip = base.backend.db.session.get(base.backend.Trip, early["trip_id"])
            trip.status = "completed"
            base.backend.db.session.commit()
        self.assertEqual(self.answer(early).status_code, 409)
        self.assertEqual(self.report(early, uid="stranger").status_code, 403)
        self.assertEqual(self.report(early, text="  ").status_code, 400)
        self.assertEqual(self.report(early).status_code, 200)
        self.assertEqual(self.report(early).status_code, 409)
        self.assertEqual(self.answer(early, uid="driver-b").status_code, 403)
        self.assertEqual(self.answer(early, found="yes").status_code, 400)


if __name__ == "__main__":
    unittest.main()
