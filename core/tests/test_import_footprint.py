import os
import subprocess
import sys

from django.conf import settings

HEAVY_MODULES = ("faker", "factory", "magic")

SCRIPT = f"""
import sys
import django
django.setup()
from django.urls import get_resolver
get_resolver().url_patterns
from task_processor.celery import app
app.loader.import_default_modules()
print(",".join(m for m in {HEAVY_MODULES!r} if m in sys.modules))
"""


def test_startup_does_not_import_heavy_modules():
    result = subprocess.run(
        [sys.executable, "-c", SCRIPT],
        capture_output=True,
        text=True,
        check=True,
        cwd=settings.BASE_DIR,
        env={**os.environ, "DJANGO_SETTINGS_MODULE": settings.SETTINGS_MODULE},
    )
    assert result.stdout.strip() == ""
