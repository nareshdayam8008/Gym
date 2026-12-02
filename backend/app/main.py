import asyncio
import logging
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from . import models  # noqa: F401  (register tables)
from .config import settings
from .db import Base, SessionLocal, engine
from .errors import ApiError
from .routers import auth, dashboard, members, memberships, notifications, payments, plans, webhooks, whatsapp
from .routers.misc import audit_router, reports_router, search_router, settings_router
from .security import current_user
from .seed import seed
from .services.scheduler import scheduler_loop

logging.basicConfig(level=logging.INFO)


@asynccontextmanager
async def lifespan(app: FastAPI):
    Base.metadata.create_all(engine)
    db = SessionLocal()
    try:
        seed(db)
    finally:
        db.close()
    task = asyncio.create_task(scheduler_loop()) if app.state.run_scheduler else None
    yield
    if task:
        task.cancel()


def create_app(run_scheduler: bool = True) -> FastAPI:
    app = FastAPI(title="Gym Admin API", version="2.0.0", lifespan=lifespan)
    app.state.run_scheduler = run_scheduler
    # The Flutter web/mobile app calls this API; tokens are sent as Bearer headers (no cookies).
    app.add_middleware(CORSMiddleware, allow_origins=settings.cors_origins, allow_credentials=False,
                       allow_methods=["*"], allow_headers=["*"], expose_headers=["Content-Disposition"])

    @app.exception_handler(ApiError)
    async def api_error(_: Request, e: ApiError):
        return JSONResponse({"error": e.message, "details": e.details, "code": e.code}, status_code=e.status)

    @app.exception_handler(RequestValidationError)
    async def validation_error(_: Request, e: RequestValidationError):
        return JSONResponse({"error": "Invalid request", "details": {".".join(map(str, x["loc"][1:])): x["msg"] for x in e.errors()}}, status_code=400)

    @app.exception_handler(StarletteHTTPException)
    async def http_error(_: Request, e: StarletteHTTPException):
        return JSONResponse({"error": "Not found" if e.status_code == 404 else str(e.detail)}, status_code=e.status_code)

    @app.exception_handler(Exception)
    async def unhandled(_: Request, e: Exception):
        logging.exception("unhandled error")
        return JSONResponse({"error": "Something went wrong. Please try again."}, status_code=500)

    @app.get("/api/health")
    def health():
        return {"ok": True}

    auth_dep = [Depends(current_user)]
    app.include_router(webhooks.router, prefix="/api/webhooks")
    app.include_router(auth.router, prefix="/api/auth")
    app.include_router(auth.users_router, prefix="/api/users")
    app.include_router(dashboard.router, prefix="/api/dashboard", dependencies=auth_dep)
    app.include_router(members.router, prefix="/api/members", dependencies=auth_dep)
    app.include_router(plans.router, prefix="/api/plans", dependencies=auth_dep)
    app.include_router(memberships.router, prefix="/api/memberships", dependencies=auth_dep)
    app.include_router(payments.router, prefix="/api/payments", dependencies=auth_dep)
    app.include_router(notifications.router, prefix="/api/notifications", dependencies=auth_dep)
    app.include_router(whatsapp.router, prefix="/api/whatsapp", dependencies=auth_dep)
    app.include_router(reports_router, prefix="/api/reports", dependencies=auth_dep)
    app.include_router(settings_router, prefix="/api/settings", dependencies=auth_dep)
    app.include_router(audit_router, prefix="/api/audit", dependencies=auth_dep)
    app.include_router(search_router, prefix="/api/search", dependencies=auth_dep)

    # Serve the Flutter web build (single-page app) when present.
    web = settings.web_dir
    if web.exists():
        @app.get("/{path:path}", include_in_schema=False)
        def spa(path: str):
            if path.startswith("api/"):
                raise ApiError(404, "Not found")
            f = (web / path).resolve()
            if path and web.resolve() in f.parents and f.is_file():
                return FileResponse(f)
            return FileResponse(web / "index.html")

    return app


app = create_app()
