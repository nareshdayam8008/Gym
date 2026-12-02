import hashlib
import hmac
import os
from datetime import datetime, timedelta, timezone

import jwt
from fastapi import Depends, Request
from sqlalchemy.orm import Session

from .config import settings
from .db import get_db
from .errors import ApiError, forbidden
from .models import User

ADMINS = ("super_admin", "admin")


def hash_password(pw: str) -> str:
    salt = os.urandom(16).hex()
    h = hashlib.scrypt(pw.encode(), salt=salt.encode(), n=16384, r=8, p=1, dklen=64).hex()
    return f"scrypt${salt}${h}"


def verify_password(pw: str, stored: str) -> bool:
    try:
        _, salt, h = stored.split("$")
    except ValueError:
        return False
    calc = hashlib.scrypt(pw.encode(), salt=salt.encode(), n=16384, r=8, p=1, dklen=64).hex()
    return hmac.compare_digest(calc, h)


def password_problem(pw) -> str | None:
    if not isinstance(pw, str) or len(pw) < 8:
        return "Password must be at least 8 characters"
    if not any(c.isalpha() for c in pw) or not any(c.isdigit() for c in pw):
        return "Password must contain letters and numbers"
    return None


def make_token(user: User) -> str:
    exp = datetime.now(timezone.utc) + timedelta(hours=settings.jwt_hours)
    return jwt.encode({"sub": str(user.id), "role": user.role, "exp": exp}, settings.jwt_secret, algorithm="HS256")


def current_user(request: Request, db: Session = Depends(get_db)) -> User:
    h = request.headers.get("authorization", "")
    token = h[7:] if h.startswith("Bearer ") else request.query_params.get("token", "")
    if not token:
        raise ApiError(401, "Please log in")
    try:
        payload = jwt.decode(token, settings.jwt_secret, algorithms=["HS256"])
    except jwt.PyJWTError:
        raise ApiError(401, "Session expired. Please log in again")
    u = db.get(User, int(payload["sub"]))
    if not u or not u.is_active:
        raise ApiError(401, "Account is disabled")
    return u


def require_roles(*roles: str):
    def dep(user: User = Depends(current_user)) -> User:
        if user.role not in roles:
            raise forbidden()
        return user
    return dep


require_admin = require_roles(*ADMINS)
