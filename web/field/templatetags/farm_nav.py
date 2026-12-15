import re

from django import template
from django.contrib.admin.templatetags.admin_list import result_headers
from django.utils.html import escape
from django.utils.safestring import mark_safe

from ..models import Observation

register = template.Library()

# url_name prefixes of record screens -> the sidebar entry that owns them.
SECTIONS = {
    "field_farm_": "farms",
    "field_croprecord_": "crops",
    "field_fieldactivity_": "activities",
    "auth_user_": "team",
}


@register.simple_tag
def nav_section(request):
    """Name the sidebar entry for the current page, so list, add, edit and delete pages share it."""
    match = getattr(request, "resolver_match", None)
    name = getattr(match, "url_name", "") or ""
    if name in ("overview", "review", "reports"):
        return name
    return next((section for prefix, section in SECTIONS.items() if name.startswith(prefix)), "")


@register.filter
def initials(name):
    """One or two letters for an account avatar: "Ana Reyes" and "ana.reyes" both give AR."""
    words = [word for word in re.split(r"[\s._+]+", str(name).split("@")[0]) if word]
    return "".join(word[0] for word in words[:1] + words[1:][-1:]).upper()


@register.simple_tag(takes_context=True)
def filter_chips(context, cl, spec):
    """Return a list filter's choices as (label, url, selected) for rendering as chips."""
    return [(choice["display"], choice["query_string"], choice["selected"]) for choice in spec.choices(cl)]


@register.simple_tag
def pending_reviews():
    """How many observations wait for review: the badge in the small-screen top bar."""
    return Observation.objects.filter(review_status=Observation.Status.PENDING).count()


@register.simple_tag
def labelled_row(row, headers):
    """Render a list row with each cell's column name, so phones can lay it out without the header.

    Explicit roles keep the table semantics when CSS turns the row into a grid.
    """
    cells = []
    for cell, header in zip(row, headers):
        text = str(header["text"])
        label = escape(text[:1].upper() + text[1:])
        cells.append(re.sub(
            r"^\s*<(td|th)",
            lambda match: f'<{match[1]} data-label="{label}" role="{"rowheader" if match[1] == "th" else "cell"}"',
            str(cell), count=1,
        ))
    return mark_safe("".join(cells))  # Cells were already escaped by the admin.


@register.simple_tag
def sort_choices(cl):
    """The list's sortable columns as (label, url, direction) for the phone sort control."""
    return [(header["text"], header["url_primary"],
             ("ascending" if header["ascending"] else "descending") if header["sort_priority"] else "")
            for header in result_headers(cl) if header["sortable"]]


@register.simple_tag
def active_filters(cl):
    """How many list filters are narrowing the list."""
    return sum(any(name in cl.params for name in spec.expected_parameters()) for spec in cl.filter_specs)
