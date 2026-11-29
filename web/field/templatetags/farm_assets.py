from functools import lru_cache
from hashlib import sha256
from pathlib import Path

from django import template
from django.contrib.staticfiles import finders
from django.templatetags.static import static


register = template.Library()


@lru_cache(maxsize=32)
def _revision(stylesheet, modified_ns, size):
    return sha256(stylesheet.read_bytes()).hexdigest()[:16]


@register.simple_tag
def farm_stylesheet(name):
    url = static(name)
    location = finders.find(name)
    if not location:
        return url

    stylesheet = Path(location)
    metadata = stylesheet.stat()
    version = _revision(stylesheet, metadata.st_mtime_ns, metadata.st_size)
    return f"{url}?v={version}"
