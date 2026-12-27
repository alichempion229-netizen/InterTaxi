"""The public privacy policy that Google Play and the app link to."""

import os
import unittest
from unittest import mock

# Use a throwaway database, as the other tests do.
from test_passenger_features import backend


class PrivacyPageTests(unittest.TestCase):
    def page(self, path='/privacy', **settings):
        with mock.patch.dict(os.environ, settings):
            for name in ('DEVELOPER_NAME', 'SUPPORT_EMAIL'):
                if name not in settings:
                    os.environ.pop(name, None)
            response = backend.app.test_client().get(path)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.mimetype, 'text/html')
        return response.get_data(as_text=True)

    def test_it_is_a_privacy_policy_for_this_app(self):
        page = self.page()
        for text in ('InterTaxi', 'Сиёсати махфият', 'Privacy policy'):
            self.assertIn(text, page)

    def test_it_names_everyone_who_receives_data(self):
        page = self.page()
        for text in ('Firebase', 'OpenStreetMap', 'OSRM', 'Render'):
            self.assertIn(text, page)

    def test_it_explains_how_to_delete_the_data(self):
        self.assertIn('href="/delete-account"', self.page())
        self.assertIn('href="/privacy"', self.page('/delete-account'))

    def test_it_shows_the_developer_and_the_contact(self):
        page = self.page(DEVELOPER_NAME='A <b> Studio', SUPPORT_EMAIL='help@example.com')
        self.assertIn('A &lt;b&gt; Studio', page)
        self.assertIn('mailto:help@example.com', page)

    def test_it_never_shows_an_empty_contact(self):
        self.assertNotIn('mailto:', self.page())


if __name__ == '__main__':
    unittest.main()
