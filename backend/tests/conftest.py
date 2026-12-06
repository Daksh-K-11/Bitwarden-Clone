"""Keep tests independent of the developer's local backend/.env."""

import os

# Environment variables take precedence over .env in pydantic-settings.
os.environ["REQUIRE_APP_CHECK"] = "false"
