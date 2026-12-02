import os
import tempfile

_dir = tempfile.mkdtemp(prefix="gymtest-")
os.environ.update({
    "DATABASE_URL": f"sqlite:///{_dir}/test.db", "UPLOADS_DIR": f"{_dir}/uploads", "SEED_DEMO": "false",
    "FAKE_TODAY": "2026-12-02", "WHATSAPP_PROVIDER": "mock", "ADMIN_EMAIL": "admin@gym.local", "ADMIN_PASSWORD": "Admin@123",
})

import pytest
from fastapi.testclient import TestClient

from app.main import create_app


@pytest.fixture(scope="session")
def client():
    with TestClient(create_app(run_scheduler=False)) as c:
        tok = c.post("/api/auth/login", json={"email": "admin@gym.local", "password": "Admin@123"}).json()["token"]
        c.headers["Authorization"] = f"Bearer {tok}"
        yield c
