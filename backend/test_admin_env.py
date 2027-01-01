"""The admin password set on the server (environment) is the one that works."""
import os
import unittest
from unittest import mock

import test_booking_lifecycle as base

backend = base.backend


class AdminFromEnvironmentTest(unittest.TestCase):
    setUp = base.BookingLifecycleTest.setUp
    tearDown = base.BookingLifecycleTest.tearDown

    def login(self, password):
        return self.client.post(
            "/api/admin/login", json={"username": "boss", "password": password}
        ).status_code

    def sync(self, password):
        with mock.patch.dict(
            os.environ, {"ADMIN_USERNAME": "boss", "ADMIN_PASSWORD": password}
        ):
            backend._sync_admin_from_env()

    def test_creates_the_account_and_later_changes_its_password(self):
        self.sync("first-long-password")
        self.assertEqual(self.login("first-long-password"), 200)

        self.sync("second-long-password")

        self.assertEqual(self.login("first-long-password"), 401)
        self.assertEqual(self.login("second-long-password"), 200)

    def test_a_short_password_is_ignored(self):
        self.sync("short")
        self.assertEqual(self.login("short"), 401)


if __name__ == "__main__":
    unittest.main()
