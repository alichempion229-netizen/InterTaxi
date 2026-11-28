"""Smoke tests for the same-origin static admin panel."""

import os
import sys
import tempfile
import unittest
import io
import hashlib
import secrets
import uuid
from datetime import datetime, timedelta, timezone

from PIL import Image

_database_directory = tempfile.TemporaryDirectory(prefix='intertaxi-admin-panel-')
_database_path = os.path.join(_database_directory.name, 'admin-panel.sqlite')
os.environ['DATABASE_URL'] = f"sqlite:///{_database_path.replace(os.sep, '/')}"
os.environ.pop('ADMIN_AUTH_DISABLED', None)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import app as backend  # noqa: E402


class AdminPanelTest(unittest.TestCase):
    def setUp(self):
        self.storage = tempfile.TemporaryDirectory(prefix='intertaxi-admin-private-')
        self.old_storage_root = backend.VERIFICATION_STORAGE_ROOT
        self.old_auth_disabled = backend.ADMIN_AUTH_DISABLED
        self.old_token_verifier = backend._firebase_uid_for_token
        backend.VERIFICATION_STORAGE_ROOT = self.storage.name
        backend.ADMIN_AUTH_DISABLED = False
        with backend.app.app_context():
            backend.db.drop_all()
            backend.db.create_all()
        self.client = backend.app.test_client()

    def tearDown(self):
        backend.VERIFICATION_STORAGE_ROOT = self.old_storage_root
        backend.ADMIN_AUTH_DISABLED = self.old_auth_disabled
        backend._firebase_uid_for_token = self.old_token_verifier
        with backend.app.app_context():
            backend.db.session.remove()
        self.storage.cleanup()

    @staticmethod
    def _jpeg():
        image = Image.new('RGB', (24, 16), color=(55, 130, 210))
        content = io.BytesIO()
        image.save(content, format='JPEG')
        content.seek(0)
        return content

    def _submit(self, driver_id='driver-admin-test'):
        return self.client.post(
            '/api/driver/verifications',
            headers={'Authorization': f'Bearer test:{driver_id}'},
            data={
                'document_type': 'driving_license',
                'idempotency_key': str(uuid.uuid4()),
                'driver_name': 'Test Driver',
                'driver_phone': '+992900000000',
                'document_image': (self._jpeg(), 'document.jpg'),
                'selfie_image': (self._jpeg(), 'selfie.jpg'),
            },
            content_type='multipart/form-data',
        )

    def _admin_headers(self):
        with backend.app.app_context():
            account = backend.AdminAccount(
                username='panel-reviewer',
                password_hash=backend._password_hash(secrets.token_urlsafe(48)),
            )
            backend.db.session.add(account)
            backend.db.session.flush()
            token = secrets.token_urlsafe(32)
            backend.db.session.add(backend.AdminSession(
                token_hash=hashlib.sha256(token.encode('utf-8')).hexdigest(),
                admin_id=account.id,
                expires_at=datetime.now(timezone.utc) + timedelta(hours=1),
            ))
            backend.db.session.commit()
        return {'Authorization': f'Bearer {token}'}

    def test_admin_panel_is_served_without_admin_or_secret_configuration(self):
        self.assertIsNone(backend.app.config.get('SECRET_KEY'))

        response = self.client.get('/admin')

        self.assertEqual(response.status_code, 200)
        self.assertIn('text/html', response.content_type)
        page = response.get_data(as_text=True)
        self.assertIn('src="app.js"', page)
        self.assertIn('src="i18n.js"', page)
        self.assertIn('href="styles.css"', page)

    def test_admin_panel_assets_are_served_by_flask(self):
        for asset in ('styles.css', 'i18n.js', 'app.js'):
            with self.subTest(asset=asset):
                response = self.client.get(f'/admin/{asset}')
                self.assertEqual(response.status_code, 200)
                self.assertGreater(len(response.get_data()), 0)
        self.assertIn('--accent:', self.client.get('/admin/styles.css').get_data(as_text=True))
        script = self.client.get('/admin/app.js').get_data(as_text=True)
        self.assertIn('/images/${kind}', script)
        self.assertIn('URL.createObjectURL(await response.blob())', script)

    def test_admin_can_list_submission_and_fetch_both_private_images(self):
        backend._firebase_uid_for_token = lambda token: token.removeprefix('test:')
        submitted = self._submit()
        self.assertEqual(submitted.status_code, 201, submitted.get_json())
        verification_id = submitted.get_json()['verification']['id']
        denied = self.client.get('/api/admin/verifications')
        self.assertEqual(denied.status_code, 401)
        headers = self._admin_headers()
        listing = self.client.get(
            '/api/admin/verifications?status=pending', headers=headers,
        )
        self.assertEqual(listing.status_code, 200, listing.get_json())
        self.assertEqual(listing.get_json()['total'], 1)
        self.assertEqual(listing.get_json()['items'][0]['id'], verification_id)
        self.assertEqual(listing.get_json()['items'][0]['driver_id'], 'driver-admin-test')
        self.assertEqual(listing.get_json()['items'][0]['driver_name'], 'Test Driver')
        self.assertEqual(listing.get_json()['items'][0]['driver_phone'], '+992900000000')
        detail = self.client.get(
            f'/api/admin/verifications/{verification_id}', headers=headers,
        )
        self.assertEqual(detail.status_code, 200, detail.get_json())
        self.assertEqual(detail.get_json()['verification']['driver_id'], 'driver-admin-test')
        self.assertEqual(detail.get_json()['verification']['driver_name'], 'Test Driver')
        self.assertEqual(detail.get_json()['verification']['driver_phone'], '+992900000000')
        for kind in ('document', 'selfie'):
            with self.subTest(kind=kind):
                image = self.client.get(
                    f'/api/admin/verifications/{verification_id}/images/{kind}',
                    headers=headers,
                )
                self.assertEqual(image.status_code, 200, image.get_data(as_text=True))
                self.assertEqual(image.mimetype, 'image/jpeg')
                self.assertTrue(image.get_data().startswith(b'\xff\xd8\xff'))
                self.assertIn('no-store', image.headers['Cache-Control'])


if __name__ == '__main__':
    unittest.main()
