from fastapi import APIRouter

from app.api import (
    activities,
    auth,
    entries,
    export,
    habits,
    me,
    plans,
    sessions,
    stats,
    summaries,
    usage,
)

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(me.router)
api_router.include_router(sessions.router)
api_router.include_router(export.router)
api_router.include_router(entries.router)
api_router.include_router(activities.router)
api_router.include_router(plans.router)
api_router.include_router(habits.router)
api_router.include_router(usage.router)
api_router.include_router(stats.router)
api_router.include_router(summaries.router)
