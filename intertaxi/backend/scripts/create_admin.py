"""Create the first verification admin using environment supplied credentials."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app import AdminAccount, app, db, _password_hash  # noqa: E402


def main():
    username = os.environ.get('ADMIN_USERNAME', '').strip()
    password = os.environ.get('ADMIN_PASSWORD', '')
    if not username or not password:
        raise SystemExit('Set ADMIN_USERNAME and ADMIN_PASSWORD in the environment.')
    if len(username) > 120 or len(password) < 14:
        raise SystemExit('Username must be at most 120 characters; password must be at least 14 characters.')
    with app.app_context():
        if AdminAccount.query.filter_by(username=username).first() is not None:
            raise SystemExit('That admin username already exists.')
        db.session.add(AdminAccount(username=username, password_hash=_password_hash(password)))
        db.session.commit()
    print('Admin account created.')


if __name__ == '__main__':
    main()
