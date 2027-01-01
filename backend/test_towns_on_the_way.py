"""Tests for passengers who ride only a part of a driver's route."""
import os
import sys
import tempfile
import unittest

_database_directory = tempfile.TemporaryDirectory(prefix="intertaxi-towns-")
_database_path = os.path.join(_database_directory.name, "towns.sqlite")
os.environ["DATABASE_URL"] = f"sqlite:///{_database_path.replace(os.sep, '/')}"
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import app as backend  # noqa: E402

DRIVER = "driver-a"
RIDER = "passenger-a"
STOPS = [
    {"name": "Ваҳдат", "share": 170},
    {"name": "Норак", "share": 430},
    {"name": "Данғара", "share": 610},
]


class TownsOnTheWayTest(unittest.TestCase):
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

    def post(self, path, uid, body=None):
        return self.client.post(
            path, headers={"Authorization": f"Bearer {uid}"}, json=body or {}
        )

    def try_trip(self, **changes):
        return self.post("/api/trips", DRIVER, {
            "from_location": "Душанбе", "to_location": "Кӯлоб",
            "departure_time": "2099-10-08T08:00:00", "duration_minutes": 200,
            "price": 100, "available_seats": 4, "stops": STOPS, **changes,
        })

    def post_trip(self, **changes):
        response = self.try_trip(**changes)
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["trip"]

    def book(self, trip, uid=RIDER, phone="992900000002", **changes):
        return self.post("/api/bookings", uid, {
            "trip_id": trip["id"], "passenger_phone": phone, **changes,
        })

    def booked(self, trip, **changes):
        response = self.book(trip, **changes)
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["booking"]

    def approve(self, booking):
        response = self.post(
            f"/api/bookings/{booking['id']}/decision", DRIVER,
            {"decision": "approved"},
        )
        self.assertEqual(response.status_code, 200, response.get_json())

    def test_stops_are_kept_and_listed(self):
        self.assertEqual(self.post_trip()["stops"], STOPS)
        trips = self.client.get(
            "/api/trips", query_string={"from": "Ваҳдат", "to": "Данғара"}
        ).get_json()["trips"]
        self.assertEqual(trips[0]["stops"], STOPS)

    def test_a_trip_without_stops_works_as_before(self):
        trip = self.post_trip(stops=None)
        self.assertEqual(trip["stops"], [])
        booking = self.booked(trip)
        self.assertEqual(
            (booking["from_location"], booking["to_location"], booking["seat_price"]),
            ("Душанбе", "Кӯлоб", 100),
        )

    def test_bad_stops_are_refused(self):
        for stops in (
            "Ваҳдат",
            ["Ваҳдат"],
            [{"name": "", "share": 100}],
            [{"name": "Ваҳдат", "share": 0}],
            [{"name": "Ваҳдат", "share": 1000}],
            [{"name": "Ваҳдат", "share": True}],
            [{"name": "Ваҳдат", "share": "100"}],
            [{"name": "душанбе ", "share": 100}],
            [{"name": "Кӯлоб", "share": 100}],
            list(reversed(STOPS)),
            [{"name": "Ваҳдат", "share": 100}, {"name": "ваҳдат", "share": 200}],
            [{"name": f"Ш{i}", "share": i + 1} for i in range(11)],
        ):
            self.assertEqual(self.try_trip(stops=stops).status_code, 400, stops)

    def test_part_route_has_its_own_places_price_and_time(self):
        booking = self.booked(
            self.post_trip(), from_location=" ваҳдат", to_location="Данғара"
        )
        self.assertEqual(
            (booking["from_location"], booking["to_location"]), ("Ваҳдат", "Данғара")
        )
        self.assertEqual(booking["seat_price"], 44)
        self.assertEqual(booking["departure_time"], "2099-10-08T08:34:00")
        self.assertIn("Ваҳдат → Данғара", self.pushes[0][2])
        self.assertIn("44", self.pushes[0][2])

    def test_driver_sees_the_part_route(self):
        self.booked(self.post_trip(), from_location="Норак", to_location="Кӯлоб")
        seen = self.client.get(
            "/api/bookings?driver_id=x", headers={"Authorization": f"Bearer {DRIVER}"}
        ).get_json()["bookings"][0]
        self.assertEqual(
            (seen["from_location"], seen["to_location"], seen["seat_price"]),
            ("Норак", "Кӯлоб", 57),
        )
        self.assertEqual(seen["departure_time"], "2099-10-08T09:26:00")

    def test_wrong_way_or_unknown_town_is_refused(self):
        trip = self.post_trip()
        for start, end in (
            ("Данғара", "Ваҳдат"), ("Ваҳдат", "Ваҳдат"),
            ("Хуҷанд", "Кӯлоб"), ("Ваҳдат", ""),
        ):
            response = self.book(trip, from_location=start, to_location=end)
            self.assertEqual(response.status_code, 409, (start, end))

    def test_earnings_add_each_passengers_own_price(self):
        trip = self.post_trip()
        whole = self.booked(trip)
        part = self.booked(
            trip, uid="passenger-b", phone="992900000003", requested_seats=2,
            from_location="Ваҳдат", to_location="Данғара",
        )
        self.approve(whole)
        self.approve(part)
        self.post(f"/api/trips/{trip['id']}/start", DRIVER)
        result = self.post(f"/api/trips/{trip['id']}/complete", DRIVER).get_json()
        self.assertEqual((result["amount"], result["seats"]), (100 + 2 * 44, 3))

    def test_no_show_and_street_passengers_still_count_right(self):
        trip = self.post_trip()
        part = self.booked(trip, from_location="Ваҳдат", to_location="Данғара")
        self.approve(part)
        self.post(f"/api/trips/{trip['id']}/street-passengers", DRIVER, {"delta": 1})
        self.post(f"/api/trips/{trip['id']}/start", DRIVER)
        with backend.app.app_context():
            backend.db.session.get(backend.Booking, part["id"]).no_show = True
            backend.db.session.commit()
        result = self.post(f"/api/trips/{trip['id']}/complete", DRIVER).get_json()
        self.assertEqual((result["amount"], result["seats"]), (100, 1))

    def test_parcel_keeps_the_part_route_and_its_price(self):
        trip = self.post_trip(parcel_price=30)
        parcel = self.booked(
            trip, from_location="Ваҳдат", to_location="Данғара", parcel={
                "description": "Ҳуҷҷат", "receiver_name": "Сино",
                "receiver_phone": "992900000009", "accept_rules": True,
            },
        )
        self.assertEqual(
            (parcel["from_location"], parcel["to_location"]), ("Ваҳдат", "Данғара")
        )
        self.approve(parcel)
        self.post(f"/api/trips/{trip['id']}/start", DRIVER)
        result = self.post(f"/api/trips/{trip['id']}/complete", DRIVER).get_json()
        self.assertEqual(result["amount"], 30)

    def test_waiting_passengers_on_a_part_route_are_told(self):
        for uid, start, end in (
            ("w1", "Ваҳдат", "Данғара"), ("w2", "Данғара", "Ваҳдат"),
            ("w3", "Душанбе", "Кӯлоб"),
        ):
            self.post("/api/route-alerts", uid, {
                "from_location": start, "to_location": end,
            })
        self.post_trip()
        told = {push[0]: push[2] for push in self.pushes}
        self.assertEqual(set(told), {"w1", "w3"})
        self.assertEqual(told["w1"], "Ваҳдат → Данғара: 44 сомонӣ")
        self.assertEqual(told["w3"], "Душанбе → Кӯлоб: 100 сомонӣ")

    def test_moved_departure_tells_each_passenger_their_own_time(self):
        trip = self.post_trip()
        self.booked(trip)
        self.booked(
            trip, uid="passenger-b", phone="992900000003",
            from_location="Ваҳдат", to_location="Кӯлоб",
        )
        self.pushes.clear()
        response = self.post(
            f"/api/trips/{trip['id']}/departure", DRIVER,
            {"departure_time": "2099-10-08T10:00:00"},
        )
        self.assertEqual(response.status_code, 200, response.get_json())
        told = {push[0]: push[2] for push in self.pushes}
        self.assertIn("Душанбе → Кӯлоб", told[RIDER])
        self.assertIn("10:00", told[RIDER])
        self.assertIn("Ваҳдат → Кӯлоб", told["passenger-b"])
        self.assertIn("10:34", told["passenger-b"])

    def test_old_tables_get_the_new_columns_and_keep_their_rows(self):
        trip = self.post_trip(stops=None)
        booking = self.booked(trip)
        with backend.app.app_context():
            for table, column in (("trips", "stops"), ("bookings", "seat_price")):
                backend.db.session.execute(
                    backend.text(f"ALTER TABLE {table} DROP COLUMN {column}")
                )
            backend.db.session.commit()
        backend.create_tables()
        with backend.app.app_context():
            kept = backend.db.session.get(backend.Trip, trip["id"])
            self.assertEqual(kept.to_dict()["stops"], [])
            old = backend.db.session.get(backend.Booking, booking["id"])
            self.assertEqual(old.to_dict()["seat_price"], 100)
        self.assertEqual(self.post_trip()["stops"], STOPS)


if __name__ == "__main__":
    unittest.main()
