"""An administrator can delete a driver, who then has to be verified again."""

import shutil
import tempfile
import unittest

# Use a throwaway database, as the other tests do.
from test_passenger_features import backend, DRIVER  # noqa: F401


class DeleteDriverTests(unittest.TestCase):
    def setUp(self):
        with backend.app.app_context():
            backend.db.drop_all()
            backend.db.create_all()
            db = backend.db
            db.session.add(backend.DriverVerification(
                driver_id=DRIVER, document_type='driving_license',
                document_image_key='a.jpg', selfie_image_key='b.jpg',
                status='approved', idempotency_key='one',
            ))
            db.session.add(backend.UserProfile(uid=DRIVER, first_name='Ali'))
            db.session.add(backend.Trip(
                id='trip-1', driver_id=DRIVER, owner_uid=DRIVER,
                from_location='A', to_location='B', price=10,
                available_seats=3, departure_time='2027-01-01T10:00:00',
            ))
            db.session.add(backend.Booking(
                id='booking-1', trip_id='trip-1', driver_id=DRIVER,
                passenger_uid='passenger-a', passenger_phone='900000001',
            ))
            db.session.commit()
        self.client = backend.app.test_client()
        self.original_admin = backend._admin_from_request
        self.original_root = backend.VERIFICATION_STORAGE_ROOT
        self.storage = tempfile.mkdtemp()
        backend.VERIFICATION_STORAGE_ROOT = self.storage

    def tearDown(self):
        backend._admin_from_request = self.original_admin
        backend.VERIFICATION_STORAGE_ROOT = self.original_root
        shutil.rmtree(self.storage, ignore_errors=True)
        with backend.app.app_context():
            backend.db.session.remove()

    def delete(self):
        return self.client.delete(f'/api/admin/drivers/{DRIVER}')

    def test_only_an_administrator_can_delete(self):
        self.assertEqual(self.delete().status_code, 401)
        with backend.app.app_context():
            self.assertEqual(backend.DriverVerification.query.count(), 1)

    def test_driver_data_is_removed_and_verification_is_needed_again(self):
        backend._admin_from_request = lambda: backend.AdminAccount(
            id='admin-1', username='admin', password_hash='x',
        )

        self.assertEqual(self.delete().status_code, 200)

        with backend.app.app_context():
            self.assertFalse(backend._driver_is_approved(DRIVER))
            self.assertEqual(backend.DriverVerification.query.count(), 0)
            self.assertEqual(backend.Trip.query.count(), 0)
            self.assertIsNone(backend.db.session.get(backend.UserProfile, DRIVER))
            self.assertEqual(
                backend.db.session.get(backend.Booking, 'booking-1').status,
                'rejected',
            )
            log = backend.VerificationAuditLog.query.one()
            self.assertEqual((log.action, log.actor_admin_id), ('deleted', 'admin-1'))
        self.assertEqual(self.delete().status_code, 404)


if __name__ == '__main__':
    unittest.main()
