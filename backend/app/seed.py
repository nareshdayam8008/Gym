"""Creates the first Super Admin and (optionally) demo data on an empty database."""
import random
from datetime import timedelta

from sqlalchemy.orm import Session

from .config import settings
from .models import AuditLog, GymPlan, Member, Membership, Payment, User
from .security import hash_password
from .utils.dates import calc_expiry, today


def seed(db: Session):
    if db.query(User).count():
        return
    db.add(User(name="Super Admin", email=settings.admin_email.lower(), password_hash=hash_password(settings.admin_password), role="super_admin"))
    db.commit()
    print(f"Created Super Admin: {settings.admin_email} (change the password after first login)")
    if settings.seed_demo:
        seed_demo(db)


def seed_demo(db: Session):
    db.add_all([User(name="Priya Manager", email="manager@gym.local", password_hash=hash_password("Manager@123"), role="admin"),
                User(name="Front Desk", email="staff@gym.local", password_hash=hash_password("Staff@123"), role="staff")])
    plans = [GymPlan(name=n, duration_value=v, duration_unit=u, price=p, description=d) for n, v, u, p, d in [
        ("1 Month", 1, "months", 1000, "Standard monthly gym access"), ("3 Months", 3, "months", 2700, "Quarterly membership – save 10%"),
        ("6 Months", 6, "months", 5000, "Half-yearly membership"), ("1 Year", 12, "months", 9000, "Annual membership – best value"),
        ("Personal Training", 1, "months", 3500, "Monthly gym access with a personal trainer"), ("15 Days Trial", 15, "days", 600, "Short trial pass")]]
    db.add_all(plans)
    db.flush()
    rnd = random.Random(7)
    t = today()
    names = ["Rahul Kumar", "Suresh Reddy", "Arjun Sharma", "Ravi Teja", "Priya Nair", "Anjali Gupta", "Vikram Singh", "Sneha Patil",
             "Karthik Iyer", "Meera Joshi", "Aditya Rao", "Pooja Mehta", "Rohan Das", "Kavya Menon", "Sanjay Verma", "Divya Pillai",
             "Manoj Yadav", "Neha Kapoor", "Arun Prakash", "Lakshmi Devi", "Imran Khan", "Fatima Shaikh", "Deepak Chauhan",
             "Swathi Rao", "Nikhil Jain", "Harini S", "Gopal Krishna", "Tanvi Desai"]
    female = {"Priya", "Anjali", "Sneha", "Meera", "Pooja", "Kavya", "Divya", "Neha", "Lakshmi", "Fatima", "Swathi", "Harini", "Tanvi"}
    # expiry offsets exercise every status: expiring soon/today, expired, active
    offsets = [5, -2, -4, 3, 0, 40, 120, 1, -15, 65, 7, 200, -40, 25, 90, -1, 2, 150, 10, 300, 18, -8, 55, 6, 33, 80, -25, 14]
    plan_idx = [0, 1, 0, 2, 0, 3, 2, 4, 0, 1, 0, 3, 1, 0, 2, 0, 4, 3, 1, 3, 0, 0, 2, 1, 0, 1, 0, 5]
    methods = ["upi", "cash", "card", "upi", "bank_transfer", "cash"]
    pay_n = 1
    for i, name in enumerate(names):
        m = Member(member_code=f"TMP{i}", full_name=name, gender="female" if name.split()[0] in female else "male",
                   date_of_birth=t.replace(year=1985 + rnd.randint(0, 19), month=rnd.randint(1, 9), day=rnd.randint(10, 28)),
                   phone=str(9000000000 + rnd.randint(0, 999999999)), whatsapp_opt_in=i != 7,
                   email=name.lower().replace(" ", ".") + "@example.com", address=f"{10 + i}, MG Road, Hyderabad",
                   emergency_contact_name="Family Contact", emergency_contact_phone=str(8000000000 + rnd.randint(0, 999999999)),
                   joining_date=t, status="inactive" if i == 20 else "active", created_by=1)
        db.add(m)
        db.flush()
        m.member_code = f"GYM{m.id:04d}"
        periods = []
        expiry = t + timedelta(days=offsets[i])
        for h in range(1 + i % 3):
            p = plans[plan_idx[i]] if h == 0 else plans[0 if h % 2 else 1]
            approx = p.duration_value if p.duration_unit == "days" else p.duration_value * 30
            start = next((expiry - timedelta(days=approx + k) for k in range(-3, 4)
                          if calc_expiry(expiry - timedelta(days=approx + k), p.duration_value, p.duration_unit) == expiry),
                         expiry - timedelta(days=approx))
            periods.insert(0, (start, expiry, p))
            expiry = start - timedelta(days=1 + (10 if h == 0 and i % 4 == 0 else 0))
        m.joining_date = periods[0][0]
        for idx, (start, exp, p) in enumerate(periods):
            disc = 200 if idx == 0 and i % 5 == 0 else 0
            final = p.price - disc
            ms = Membership(member_id=m.id, plan_id=p.id, plan_name=p.name, duration_value=p.duration_value, duration_unit=p.duration_unit,
                            start_date=start, expiry_date=exp, price=p.price, discount=disc, final_amount=final, is_renewal=idx > 0, created_by=1)
            db.add(ms)
            db.flush()
            last = idx == len(periods) - 1
            status = "pending" if last and i % 7 == 3 else "partial" if last and i % 6 == 2 else "paid"
            paid = final if status == "paid" else round(final / 2) if status == "partial" else 0
            method = None if status == "pending" else methods[(i + idx) % len(methods)]
            db.add(Payment(payment_code=f"PAY{pay_n:05d}", member_id=m.id, membership_id=ms.id, plan_name=p.name, amount=p.price,
                           discount=disc, final_amount=final, amount_paid=paid, payment_method=method, payment_date=min(start, t),
                           transaction_ref=f"TXN{100000 + pay_n * 37}" if method and method != "cash" else None, status=status, created_by=1))
            pay_n += 1
    db.add(AuditLog(user_id=1, user_name="System", action="seed", entity_type="system", description="Demo data created"))
    db.commit()
    print("Demo data created (manager@gym.local / Manager@123, staff@gym.local / Staff@123)")
