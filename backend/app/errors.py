class ApiError(Exception):
    """Errors returned to the app as {"error", "details", "code"}."""

    def __init__(self, status: int, message: str, details: dict | None = None, code: str | None = None):
        self.status, self.message, self.details, self.code = status, message, details, code


def bad_request(msg, details=None, code=None): return ApiError(400, msg, details, code)
def not_found(what="Record"): return ApiError(404, f"{what} not found")
def conflict(msg, details=None, code=None): return ApiError(409, msg, details, code)
def forbidden(msg="You do not have permission to perform this action"): return ApiError(403, msg)


def require_valid(errors: dict):
    if errors:
        first = next(iter(errors.values()))
        raise bad_request(first if len(errors) == 1 else "Please correct the highlighted fields", errors)
