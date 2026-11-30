"""Run the account-deletion jobs once (for cron / Cloud Scheduler):

    python -m app.jobs
"""

from .config import get_settings
from .main import _deletion_service

if __name__ == "__main__":
    settings = get_settings()
    print(_deletion_service(id(settings)).run_due())
