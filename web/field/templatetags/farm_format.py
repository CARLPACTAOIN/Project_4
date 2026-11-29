from decimal import Decimal, InvalidOperation

from django import template


register = template.Library()


@register.filter
def quantity(value):
    """Format a measured amount without padded zeros: 12.500 -> "12.5", 1500 -> "1,500"."""
    try:
        number = Decimal(value)
    except (InvalidOperation, TypeError, ValueError):
        return value
    text = f"{number:,f}"
    return text.rstrip("0").rstrip(".") if "." in text else text
