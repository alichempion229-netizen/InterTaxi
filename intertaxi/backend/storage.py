"""Private storage backends for driver verification images."""

import os
from pathlib import Path


class LocalPrivateStorage:
    """Development-only storage outside the public uploads directory."""

    def __init__(self, root):
        self.root = Path(root).resolve()

    def put(self, key, data):
        if Path(key).name != key:
            raise ValueError('Invalid storage key')
        self.root.mkdir(mode=0o700, parents=True, exist_ok=True)
        try:
            os.chmod(self.root, 0o700)
        except OSError:
            pass
        path = self.root / key
        # os.fdopen is avoided on purpose: eventlet monkey-patching breaks it on Windows.
        flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, 'O_BINARY', 0)
        descriptor = os.open(path, flags, 0o600)
        try:
            view = memoryview(data)
            while view:
                written = os.write(descriptor, view)
                view = view[written:]
        finally:
            os.close(descriptor)
        return key

    def get(self, key):
        if Path(key).name != key:
            raise FileNotFoundError(key)
        return (self.root / key).read_bytes()

    def delete(self, key):
        if Path(key).name != key:
            return
        try:
            (self.root / key).unlink()
        except FileNotFoundError:
            pass


class S3PrivateStorage:
    """Private S3-compatible object storage (AWS, Cloudflare R2, Supabase)."""

    def __init__(self, endpoint, bucket, access_key, secret_key, region):
        if not all((endpoint, bucket, access_key, secret_key, region)):
            raise RuntimeError('S3 verification storage is not fully configured')
        import boto3

        self.bucket = bucket
        self.client = boto3.client(
            's3', endpoint_url=endpoint, aws_access_key_id=access_key,
            aws_secret_access_key=secret_key, region_name=region,
        )

    def put(self, key, data):
        self.client.put_object(Bucket=self.bucket, Key=key, Body=data,
                               ContentType='image/jpeg')
        return key

    def get(self, key):
        response = self.client.get_object(Bucket=self.bucket, Key=key)
        return response['Body'].read()

    def delete(self, key):
        self.client.delete_object(Bucket=self.bucket, Key=key)


def create_verification_storage(env=None):
    env = env or os.environ
    backend = env.get('VERIFICATION_STORAGE_BACKEND', 'local').strip().lower()
    if backend == 'local':
        return LocalPrivateStorage(env.get('VERIFICATION_STORAGE_ROOT', 'private_verifications'))
    if backend == 's3':
        return S3PrivateStorage(
            env.get('VERIFICATION_S3_ENDPOINT', '').strip(),
            env.get('VERIFICATION_S3_BUCKET', '').strip(),
            env.get('VERIFICATION_S3_ACCESS_KEY_ID', '').strip(),
            env.get('VERIFICATION_S3_SECRET_ACCESS_KEY', '').strip(),
            env.get('VERIFICATION_S3_REGION', '').strip(),
        )
    raise RuntimeError('VERIFICATION_STORAGE_BACKEND must be local or s3')