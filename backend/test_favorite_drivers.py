"""Tests for the drivers a passenger keeps as favourites."""
import os
import sys
import tempfile
import unittest

_database_directory = tempfile.TemporaryDirectory(prefix="intertaxi-favorites-")
_database_path = os.path.join(_database_directory.name, "favorites.sqlite")
os.environ["DATABASE_URL"] = f"sqlite:///{_database_path.replace(os.sep, '/')}"
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import app as backend  # noqa: E402

DRIVER = "driver-a"
PASSENGER = "passenger-a"


class FavoriteDriversTest(unittest.TestCase):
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

    def post_trip(self):
        response = self.client.post("/api/trips", headers=self.headers(DRIVER), json={
            "driver_name": "Фаррух", "driver_phone": "992900000001",
            "from_location": "Кӯлоб", "to_location": "Душанбе",
            "departure_time": "2099-10-08T08:00:00", "price": 100,
            "available_seats": 3,
        })
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["trip"]

    def add(self, trip_id, uid=PASSENGER):
        return self.client.post(
            "/api/favorite-drivers", headers=self.headers(uid),
            json={"trip_id": trip_id},
        )

    def favorites(self, uid=PASSENGER, query=""):
        response = self.client.get(
            f"/api/favorite-drivers{query}", headers=self.headers(uid)
        )
        self.assertEqual(response.status_code, 200, response.get_json())
        return response.get_json()

    def test_a_driver_is_listed_once_with_rides_and_no_phone(self):
        trip = self.post_trip()
        first = self.add(trip["id"]).get_json()["id"]
        self.assertEqual(self.add(trip["id"]).get_json()["id"], first)
        [driver] = self.favorites()["drivers"]
        self.assertEqual((driver["id"], driver["name"]), (first, "Фаррух"))
        self.assertEqual([ride["id"] for ride in driver["trips"]], [trip["id"]])
        self.assertEqual(driver["trips"][0]["driver_phone"], "")
        self.assertEqual(
            self.favorites(query=f"?trip_id={trip['id']}"), {"favorite_id": first}
        )

    def test_a_new_ride_notifies_the_passenger(self):
        self.add(self.post_trip()["id"])
        self.pushes.clear()
        self.post_trip()
        self.assertEqual([push[0] for push in self.pushes], [PASSENGER])

    def test_only_the_passenger_removes_it(self):
        trip = self.post_trip()
        favorite = self.add(trip["id"]).get_json()["id"]
        url = f"/api/favorite-drivers/{favorite}"
        self.client.delete(url, headers=self.headers("someone-else"))
        self.assertEqual(len(self.favorites()["drivers"]), 1)
        self.client.delete(url, headers=self.headers(PASSENGER))
        self.assertEqual(self.favorites()["drivers"], [])

    def test_needs_sign_in_and_a_real_ride_of_someone_else(self):
        self.assertEqual(self.client.get("/api/favorite-drivers").status_code, 401)
        self.assertEqual(self.add("missing").status_code, 404)
        self.assertEqual(self.add(self.post_trip()["id"], uid=DRIVER).status_code, 409)

    def test_deleting_either_account_removes_the_favorite(self):
        for gone in (PASSENGER, DRIVER):
            self.add(self.post_trip()["id"])
            with backend.app.app_context():
                backend._delete_favorites(gone)
                backend.db.session.commit()
                self.assertEqual(backend.FavoriteDriver.query.count(), 0, gone)


if __name__ == "__main__":
    unittest.main()
