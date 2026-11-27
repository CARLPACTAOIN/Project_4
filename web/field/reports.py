from django.contrib import admin
from django.contrib.admin.views.decorators import staff_member_required
from django.core.exceptions import PermissionDenied
from django.db.models import Count, Sum
from django.shortcuts import render
from django.views.decorators.http import require_safe

from .models import CropRecord, Farm, FieldActivity


@staff_member_required
@require_safe
def summary(request):
    if not request.user.is_superuser:
        raise PermissionDenied

    plantings = (
        CropRecord.objects.values("crop_type").annotate(total=Count("id")).order_by("crop_type")
    )
    harvests = (
        FieldActivity.objects.filter(activity_type=FieldActivity.Type.HARVEST)
        .values("crop_record__crop_type", "unit")
        .annotate(total=Sum("quantity"))
        .order_by("crop_record__crop_type", "unit")
    )
    return render(request, "field/reports.html", {
        **admin.site.each_context(request),
        "title": "Farm reports",
        "farm_count": Farm.objects.count(),
        "plantings": plantings,
        "harvests": harvests,
    })
