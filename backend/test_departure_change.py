"""Tests for a driver moving the departure time of an announced trip."""
import unittest

import test_booking_lifecycle as base


class DepartureChangeTest(unittest.TestCase):
    setUp = base.BookingLifecycleTest.setUp
    tearDown = base.BookingLifecycleTest.tearDown
    headers = staticmethod(base.BookingLifecycleTest.headers)
    post_trip = base.BookingLifecycleTest.post_trip
    book = base.BookingLifecycleTest.book
    booked = base.BookingLifecycleTest.booked
    decide = base.BookingLifecycleTest.decide
    mine = base.BookingLifecycleTest.mine

    def move(self, trip, when="2099-10-08T10:30:00", uid=base.DRIVER):
        return self.client.post(
            f"/api/trips/{trip['id']}/departure",
            headers=self.headers(uid), json={"departure_time": when},
        )

    def test_passengers_see_and_hear_about_the_new_time(self):
        trip = self.post_trip()
        booking = self.booked(trip)
        self.decide(booking)
        self.pushes.clear()

        response = self.move(trip)

        self.assertEqual(response.status_code, 200, response.get_json())
        mine = self.mine()[0]
        self.assertEqual(mine["departure_time"], "2099-10-08T10:30:00")
        self.assertIn("08.10 10:30", mine["decision_message"])
        self.assertEqual([push[0] for push in self.pushes], [base.PASSENGER])
        self.assertIn("08.10 10:30", self.pushes[0][2])

    def test_only_the_owner_a_future_time_and_before_the_start(self):
        trip = self.post_trip()
        self.assertEqual(self.move(trip, uid="driver-b").status_code, 403)
        self.assertEqual(self.move(trip, when="soon").status_code, 400)
        self.assertEqual(self.move(trip, when="2001-01-01T08:00:00").status_code, 400)
        self.client.post(
            f"/api/trips/{trip['id']}/start", headers=self.headers(base.DRIVER)
        )
        self.assertEqual(self.move(trip).status_code, 409)


if __name__ == "__main__":
    unittest.main()
