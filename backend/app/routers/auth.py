import time

from fastapi import APIRouter, Depends, Request
from sqlalchemy.orm import Session

from ..db import get_db
from ..errors import ApiError, bad_request, conflict, not_found, require_valid
from ..models import User, now
from ..security import current_user, hash_password, make_token, password_problem, require_roles, verify_password
from ..services.audit import audit
from ..utils.validation import is_email, normalize_phone, one_of, opt, s
from .common import body

router = APIRouter()
users_router = APIRouter(dependencies=[Depends(require_roles("super_admin"))])
_attempts: dict[str, tuple[int, float]] = {}
ROLES = ("super_admin", "admin", "staff")


def user_dict(u: User):
    return {"id": u.id, "name": u.name, "email": u.email, "phone": u.phone, "role": u.role, "is_active": u.is_active,
            "last_login_at": u.last_login_at, "created_at": u.created_at}


@router.post("/login")
async def login(request: Request, db: Session = Depends(get_db)):
    b = await body(request)
    email, pw = s(b.get("email")).lower(), str(b.get("password") or "")
    if not email or not pw:
        raise bad_request("Enter email and password")
    key = f"{email}|{request.client.host if request.client else ''}"
    n, until = _attempts.get(key, (0, 0))
    if until > time.time():
        raise ApiError(429, "Too many failed attempts. Try again in a few minutes.")
    u = db.query(User).filter(User.email == email).first()
    if not u or not verify_password(pw, u.password_hash):
        n += 1
        _attempts[key] = (n, time.time() + 300 if n >= 5 else 0)
        raise ApiError(401, "Invalid email or password")
    if not u.is_active:
        raise ApiError(403, "Your account has been disabled")
    _attempts.pop(key, None)
    u.last_login_at = now()
    audit(db, user=u, action="auth.login", entity_type="user", entity_id=u.id, description=f"{u.name} logged in")
    db.commit()
    return {"token": make_token(u), "user": user_dict(u)}


@router.post("/logout")
def logout(user: User = Depends(current_user), db: Session = Depends(get_db)):
    audit(db, user=user, action="auth.logout", entity_type="user", entity_id=user.id, description=f"{user.name} logged out")
    db.commit()
    return {"ok": True}


@router.get("/me")
def me(user: User = Depends(current_user)):
    return user_dict(user)


@router.put("/me")
async def update_me(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    b = await body(request)
    e = {}
    name, email = s(b.get("name")), s(b.get("email")).lower()
    if not name:
        e["name"] = "Name is required"
    if not is_email(email):
        e["email"] = "Enter a valid email"
    phone = normalize_phone(b.get("phone")) if s(b.get("phone")) else None
    if s(b.get("phone")) and not phone:
        e["phone"] = "Enter a valid phone number"
    require_valid(e)
    if db.query(User).filter(User.email == email, User.id != user.id).first():
        raise conflict("Email already in use", {"email": "Duplicate"})
    old = {"name": user.name, "email": user.email}
    u = db.get(User, user.id)
    u.name, u.email, u.phone = name, email, phone
    audit(db, user=u, action="user.profile", entity_type="user", entity_id=u.id, description=f"{name} updated their profile",
          old=old, new={"name": name, "email": email})
    db.commit()
    return user_dict(u)


@router.post("/change-password")
async def change_password(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    b = await body(request)
    u = db.get(User, user.id)
    if not verify_password(str(b.get("currentPassword") or ""), u.password_hash):
        raise bad_request("Current password is incorrect", {"currentPassword": "Incorrect"})
    p = password_problem(b.get("newPassword"))
    if p:
        raise bad_request(p, {"newPassword": p})
    u.password_hash = hash_password(b["newPassword"])
    audit(db, user=u, action="user.password", entity_type="user", entity_id=u.id, description=f"{u.name} changed their password")
    db.commit()
    return {"ok": True}


@users_router.get("")
def list_users(db: Session = Depends(get_db)):
    return [user_dict(u) for u in db.query(User).order_by(User.id).all()]


@users_router.post("", status_code=201)
async def create_user(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    b = await body(request)
    e = {}
    name, email = s(b.get("name")), s(b.get("email")).lower()
    if not name:
        e["name"] = "Name is required"
    if not is_email(email):
        e["email"] = "Enter a valid email"
    role = one_of(e, "role", b.get("role"), ROLES, "Role")
    p = password_problem(b.get("password"))
    if p:
        e["password"] = p
    require_valid(e)
    if db.query(User).filter(User.email == email).first():
        raise conflict("A user with this email already exists", {"email": "Duplicate"})
    u = User(name=name, email=email, phone=opt(b.get("phone")), password_hash=hash_password(b["password"]), role=role)
    db.add(u)
    db.flush()
    audit(db, user=user, action="user.create", entity_type="user", entity_id=u.id, description=f"{user.name} created {role} user {name}",
          new={"name": name, "email": email, "role": role})
    db.commit()
    return user_dict(u)


@users_router.put("/{uid}")
async def update_user(uid: int, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    b = await body(request)
    u = db.get(User, uid)
    if not u:
        raise not_found("User")
    e = {}
    role = one_of(e, "role", b.get("role", u.role), ROLES, "Role")
    name = s(b.get("name", u.name))
    if not name:
        e["name"] = "Name is required"
    active = u.is_active if b.get("is_active") is None else bool(b["is_active"])
    if b.get("password"):
        p = password_problem(b["password"])
        if p:
            e["password"] = p
    require_valid(e)
    if uid == user.id and (role != "super_admin" or not active):
        raise bad_request("You cannot demote or disable your own account")
    if u.role == "super_admin" and (role != "super_admin" or not active):
        if db.query(User).filter(User.role == "super_admin", User.is_active.is_(True)).count() <= 1:
            raise bad_request("At least one active Super Admin is required")
    old = {"name": u.name, "role": u.role, "is_active": u.is_active}
    u.name, u.role, u.is_active = name, role, active
    if "phone" in b:
        u.phone = opt(b.get("phone"))
    if b.get("password"):
        u.password_hash = hash_password(b["password"])
    audit(db, user=user, action="user.update", entity_type="user", entity_id=uid,
          description=f"{user.name} updated user {name}{' (password reset)' if b.get('password') else ''}",
          old=old, new={"name": name, "role": role, "is_active": active})
    db.commit()
    return user_dict(u)
