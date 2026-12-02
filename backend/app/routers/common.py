from fastapi import Request


async def body(request: Request) -> dict:
    """Lenient JSON body: validation is done by hand to return field-level,
    user-friendly messages in the {error, details} shape the app expects."""
    try:
        data = await request.json()
    except Exception:
        return {}
    return data if isinstance(data, dict) else {}


def page_params(q, default=10):
    page = max(1, int(q.get("page") or 1)) if str(q.get("page") or "1").isdigit() else 1
    size = q.get("pageSize")
    size = min(200, max(1, int(size))) if size and str(size).isdigit() else default
    return page, size, (page - 1) * size
