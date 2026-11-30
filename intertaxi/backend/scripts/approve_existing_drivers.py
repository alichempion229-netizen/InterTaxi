"""Grandfather drivers found in existing trip history.

Safe by default: this reports counts only. Pass --apply to write the migration.
"""

import argparse
import hashlib
import os
import sys
from datetime import datetime, timezone

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import app as backend  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true', help='persist approvals (default is dry run)')
    args = parser.parse_args()

    with backend.app.app_context():
        driver_ids = {
            uid for (uid,) in backend.db.session.query(backend.Trip.owner_uid).distinct()
            if uid and uid.strip()
        }
        legacy_trips_without_owner = backend.Trip.query.filter(
            backend.Trip.owner_uid.is_(None)
        ).count()
        changes = []
        already_approved = 0
        for driver_id in driver_ids:
            latest = backend._verification_status_for(driver_id)
            if latest is not None and latest.status == 'approved':
                already_approved += 1
                continue
            changes.append((driver_id, latest))

        print(f"Existing drivers discovered from trip owner_uid: {len(driver_ids)}")
        print(f"Legacy trips without a Firebase owner_uid (not safely mappable): {legacy_trips_without_owner}")
        print(f"Already approved: {already_approved}")
        print(f"Would mark approved: {len(changes)}")
        if not args.apply:
            print('Dry run only. Re-run with --apply to commit.')
            return

        now = datetime.now(timezone.utc)
        for driver_id, verification in changes:
            if verification is None:
                # Empty keys explicitly indicate a grandfathered record with
                # no uploaded evidence; admin image routes return 404 for them.
                verification = backend.DriverVerification(
                    driver_id=driver_id,
                    document_type='passport',
                    document_image_key='',
                    selfie_image_key='',
                    status='approved',
                    reviewed_by='legacy-migration',
                    reviewed_at=now,
                    idempotency_key='legacy-' + hashlib.sha256(
                        driver_id.encode('utf-8')
                    ).hexdigest()[:48],
                )
                backend.db.session.add(verification)
                backend.db.session.flush()
            else:
                verification.status = 'approved'
                verification.reject_reason = None
                verification.reviewed_by = 'legacy-migration'
                verification.reviewed_at = now
                verification.updated_at = now
            backend.db.session.add(backend.VerificationAuditLog(
                verification_id=verification.id,
                actor_admin_id='legacy-migration',
                action='legacy_approved',
                reason='Existing driver approved by manual migration.',
                created_at=now,
            ))
        backend.db.session.commit()
        print(f"Committed approvals: {len(changes)}")


if __name__ == '__main__':
    main()
