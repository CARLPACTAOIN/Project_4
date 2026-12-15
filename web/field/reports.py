import csv
from collections import defaultdict
from datetime import date, timedelta
from decimal import Decimal
from fractions import Fraction

from django.contrib import admin
from django.contrib.admin.views.decorators import staff_member_required
from django.core.exceptions import PermissionDenied
from django.db.models import Count, Exists, Max, OuterRef, Q, Subquery, Sum
from django.db.models.functions import TruncMonth
from django.http import HttpResponse
from django.shortcuts import render
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.http import require_safe

from .models import CropRecord, Farm, FieldActivity, Observation

ACTIVITY_WINDOW = 90  # days of field work the activity chart and farm table look back over
CALENDAR_MONTHS = 6
LOW_YIELD_SHARE = Fraction("0.75")
OUTLOOK_DAYS = 30
VISIT_DUE_DAYS = 14
REVIEW_WAIT_DAYS = 7
GPS_ACCURACY_LIMIT_M = 30
ACTION_LIST_LIMIT = 10


def with_share(rows, key="total"):
    """Add each row's length as a percentage of the largest value, for bar widths."""
    largest = max((row[key] for row in rows), default=0) or 1
    return [dict(row, share=round(float(row[key]) / float(largest) * 100, 1)) for row in rows]


def add_months(day, count):
    month = day.month - 1 + count
    return date(day.year + month // 12, month % 12 + 1, 1)


def round_for_display(value):
    """Yields and percentages are estimates: show whole numbers (one decimal for small values)."""
    if value is None:
        return None
    return Decimal(round(value)) if abs(value) >= 100 else Decimal(round(value * 10)).scaleb(-1)


def yield_summary(harvests):
    cycles = (
        harvests.values("crop_record_id", "crop_record__crop_type", "crop_record__farm_id",
                        "crop_record__farm__name", "crop_record__farm__area")
        .annotate(kg=Sum("quantity", filter=Q(unit=FieldActivity.Unit.KILOGRAMS)),
                  last_harvest=Max("performed_on"))
        .order_by("-last_harvest", "crop_record_id")
    )
    by_crop = defaultdict(list)
    harvested_counts = defaultdict(int)
    latest_by_farm = {}
    for cycle in cycles:
        crop_type = cycle["crop_record__crop_type"]
        harvested_counts[crop_type] += 1
        area = cycle["crop_record__farm__area"]
        # Keep yield ratios exact so a cycle at the cutoff is always flagged.
        rate = Fraction(cycle["kg"]) / Fraction(area) if area and cycle["kg"] is not None else None
        latest_by_farm.setdefault(cycle["crop_record__farm_id"], round_for_display(rate))
        if rate is not None:
            by_crop[crop_type].append({
                "farm_id": cycle["crop_record__farm_id"],
                "farm_name": cycle["crop_record__farm__name"],
                "crop_type": crop_type,
                "rate": rate,
            })

    crop_yields, low_yields = [], []
    for crop_type, harvested_count in sorted(harvested_counts.items()):
        rows = by_crop[crop_type]
        rates = [row["rate"] for row in rows]
        average = sum(rates) / len(rates) if rates else None
        flagged = [row for row in rows if len(rates) >= 2 and row["rate"] <= LOW_YIELD_SHARE * average]
        # Strip plot: each cycle as a dot on a per-crop kg/ha scale, with the average and low-yield cutoff marked.
        scale = max(rates, default=0) * Fraction(23, 20) or 1
        position = lambda value: float(round(value / scale * 1000)) / 10
        flagged_ids = {id(row) for row in flagged}
        crop_yields.append({
            "scale_max": round_for_display(scale),
            "average_pos": position(average) if average is not None else None,
            "cutoff_pos": position(LOW_YIELD_SHARE * average) if len(rates) >= 2 else None,
            "cycles": [{"farm_name": row["farm_name"], "farm_id": row["farm_id"], "rate": round_for_display(row["rate"]),
                        "pos": position(row["rate"]), "low": id(row) in flagged_ids}
                       for row in sorted(rows, key=lambda row: row["rate"])],
            "crop_type": crop_type, "harvested_count": harvested_count, "count": len(rates),
            "average": round_for_display(average),
            "minimum": round_for_display(min(rates, default=None)),
            "maximum": round_for_display(max(rates, default=None)),
            "low_farm_count": len({row["farm_id"] for row in flagged}),
        })
        for row in flagged:
            below_average = (average - row["rate"]) / abs(average) * 100 if average else None
            low_yields.append(dict(row, below_average=round_for_display(below_average)))
    low_yields.sort(key=lambda row: (row["below_average"] is None, -(row["below_average"] or 0),
                                    row["crop_type"], row["farm_name"]))
    for row in low_yields:
        row["rate"] = round_for_display(row["rate"])
    return crop_yields, low_yields, latest_by_farm


def farms_due_for_visit(farms, today):
    observations = Observation.objects.filter(farm_id=OuterRef("pk"), observed_on__lte=today)
    cutoff = today - timedelta(days=VISIT_DUE_DAYS)
    return farms.filter(~Exists(observations.filter(observed_on__gte=cutoff))).annotate(
        last_observed=Subquery(observations.order_by("-observed_on").values("observed_on")[:1])
    )


def overdue_crops(crops, today):
    harvests = FieldActivity.objects.filter(crop_record_id=OuterRef("pk"), activity_type=FieldActivity.Type.HARVEST)
    return crops.filter(expected_harvest_date__lt=today).filter(~Exists(harvests))


def action_group(query, title, empty, kind, url):
    rows = list(query[:ACTION_LIST_LIMIT + 1])
    count = query.count() if len(rows) > ACTION_LIST_LIMIT else len(rows)
    return {"title": title, "empty": empty, "kind": kind, "rows": rows[:ACTION_LIST_LIMIT],
            "count": count, "more": max(0, count - ACTION_LIST_LIMIT), "url": url}


def needs_action(today):
    review_url = reverse("review")
    review_cutoff = today - timedelta(days=REVIEW_WAIT_DAYS)
    observations = Observation.objects.select_related("farm").order_by("observed_on", "pk")
    return [
        action_group(farms_due_for_visit(Farm.objects.all(), today)
                     .order_by("name", "pk"),
                     "Not visited", "No farms are due for a visit.", "visit",
                     reverse("admin:field_farm_changelist", query={"visit_due": "yes"})),
        action_group(overdue_crops(CropRecord.objects.all(), today)
                     .select_related("farm").order_by("expected_harvest_date", "pk"),
                     "Overdue harvests", "No overdue harvests without a harvest entry.", "harvest",
                     reverse("admin:field_croprecord_changelist", query={"harvest_overdue": "yes"})),
        action_group(observations.filter(review_status=Observation.Status.CORRECTION),
                     "Corrections outstanding", "No observations need correction.", "observation",
                     f"{review_url}?status={Observation.Status.CORRECTION}"),
        action_group(observations.filter(review_status=Observation.Status.PENDING, observed_on__lt=review_cutoff),
                     "Waiting for review", "No observations have waited past the review threshold.", "waiting",
                     reverse("review", query={"status": Observation.Status.PENDING, "observed_before": review_cutoff})),
    ]


def data_quality():
    no_coordinates = Q(latitude__isnull=True) | Q(longitude__isnull=True)
    return {
        **Farm.objects.aggregate(
            no_coordinates=Count("pk", filter=no_coordinates),
            low_accuracy=Count("pk", filter=Q(location_accuracy__gt=GPS_ACCURACY_LIMIT_M)),
            trustworthy=Count("pk", filter=~no_coordinates & Q(location_accuracy__lte=GPS_ACCURACY_LIMIT_M)),
            no_area=Count("pk", filter=Q(area__isnull=True) | Q(area=0)),
            no_operator=Count("pk", filter=Q(operator__isnull=True)),
        ),
        "no_observations": CropRecord.objects.filter(
            ~Exists(Observation.objects.filter(crop_record_id=OuterRef("pk")))
        ).count(),
    }


def farm_report_rows(today, since, harvest_entries, latest_yield_by_farm):
    harvest_by_farm = defaultdict(dict)
    for row in harvest_entries.values("farm", "unit").annotate(total=Sum("quantity")):
        harvest_by_farm[row["farm"]][row["unit"]] = row["total"]
    farms = list(
        Farm.objects.select_related("operator")
        .annotate(growing=Count("croprecord", filter=Q(croprecord__expected_harvest_date__gte=today), distinct=True),
                  recent=Count("fieldactivity", filter=Q(fieldactivity__performed_on__gte=since), distinct=True),
                  last_activity=Max("fieldactivity__performed_on"))
        .order_by("name", "pk")
    )
    for farm in farms:
        farm.harvest_kg = harvest_by_farm[farm.pk].get(FieldActivity.Unit.KILOGRAMS)
        farm.harvest_sacks = harvest_by_farm[farm.pk].get(FieldActivity.Unit.SACKS)
        farm.yield_kg_ha = latest_yield_by_farm.get(farm.pk)
    return farms


def plain(total):
    """A harvest total without trailing zeros, which PostgreSQL adds and SQLite does not."""
    return None if total is None else format(total.normalize(), "f")


def csv_cell(value):
    if isinstance(value, str) and value.startswith(("=", "+", "-", "@", "\t", "\r")):
        return "'" + value
    if isinstance(value, Decimal):
        return format(value, "f")
    return value


@staff_member_required
@require_safe
def reports_csv(request):
    if not request.user.is_superuser:
        raise PermissionDenied
    today = timezone.localdate()
    since = today - timedelta(days=ACTIVITY_WINDOW)
    harvest_entries = FieldActivity.objects.filter(activity_type=FieldActivity.Type.HARVEST)
    _, _, latest_yield_by_farm = yield_summary(harvest_entries)
    farms = farm_report_rows(today, since, harvest_entries, latest_yield_by_farm)

    response = HttpResponse("\ufeff", content_type="text/csv; charset=utf-8")
    response["Content-Disposition"] = f'attachment; filename="linang-farms-{today.isoformat()}.csv"'
    writer = csv.writer(response)
    writer.writerow([
        "Farm", "Operator", "Area (ha)", "Latitude", "Longitude", "GPS accuracy (m)",
        "Trusted location", "Yield (kg/ha)", "Harvested (kg)", "Harvested (sacks)",
        "Growing", "Field work", "Last activity",
    ])
    for farm in farms:
        operator = farm.operator
        trusted = (farm.latitude is not None and farm.longitude is not None
                   and farm.location_accuracy is not None and farm.location_accuracy <= GPS_ACCURACY_LIMIT_M)
        writer.writerow(map(csv_cell, (
            farm.name, (operator.get_full_name() or operator.get_username()) if operator else None,
            farm.area, farm.latitude, farm.longitude, farm.location_accuracy, "Yes" if trusted else "No",
            farm.yield_kg_ha, plain(farm.harvest_kg), plain(farm.harvest_sacks), farm.growing, farm.recent, farm.last_activity,
        )))
    return response


@staff_member_required
@require_safe
def summary(request):
    if not request.user.is_superuser:
        raise PermissionDenied
    today = timezone.localdate()
    since = today - timedelta(days=ACTIVITY_WINDOW)

    plantings = CropRecord.objects.values("crop_type").annotate(total=Count("id")).order_by("crop_type")
    planting_chart = with_share(sorted(plantings, key=lambda row: (-row["total"], row["crop_type"])))

    harvest_entries = FieldActivity.objects.filter(activity_type=FieldActivity.Type.HARVEST)
    crop_yields, low_yields, latest_yield_by_farm = yield_summary(harvest_entries)
    yield_averages = {row["crop_type"]: row["average"] for row in crop_yields}
    harvests = (
        harvest_entries
        .values("crop_record__crop_type", "unit")
        .annotate(total=Sum("quantity"))
        .order_by("crop_record__crop_type", "unit")
    )
    # Kilograms and sacks are different measures: one chart each, never summed together.
    harvest_charts = []
    for unit, label in FieldActivity.Unit.choices:
        rows = sorted((row for row in harvests if row["unit"] == unit), key=lambda row: -row["total"])
        if rows:
            if unit == FieldActivity.Unit.KILOGRAMS:
                for row in rows:
                    row["average_yield"] = yield_averages.get(row["crop_record__crop_type"])
            harvest_charts.append({"unit": unit, "label": label, "rows": with_share(rows)})

    outlook = list(
        CropRecord.objects.filter(expected_harvest_date__range=(today, today + timedelta(days=OUTLOOK_DAYS)))
        .select_related("farm__operator").order_by("expected_harvest_date", "farm__name", "pk")
    )
    for crop in outlook:
        crop.days_away = (crop.expected_harvest_date - today).days
    action_groups = needs_action(today)

    first_month = today.replace(day=1)
    expected = {
        row["month"]: row["total"] for row in
        CropRecord.objects.filter(expected_harvest_date__gte=first_month,
                                  expected_harvest_date__lt=add_months(first_month, CALENDAR_MONTHS))
        .annotate(month=TruncMonth("expected_harvest_date")).values("month").annotate(total=Count("id"))
    }
    calendar = with_share([{"month": add_months(first_month, i), "total": expected.get(add_months(first_month, i), 0)}
                           for i in range(CALENDAR_MONTHS)])

    activity_counts = {row["activity_type"]: row["total"] for row in
                       FieldActivity.objects.filter(performed_on__gte=since)
                       .values("activity_type").annotate(total=Count("id"))}
    activity_chart = with_share([{"label": label, "total": activity_counts.get(value, 0)}
                                 for value, label in FieldActivity.Type.choices])

    review_counts = {row["review_status"]: row["total"] for row in
                     Observation.objects.values("review_status").annotate(total=Count("id"))}
    observation_total = sum(review_counts.values())
    review_split = [{"status": value, "label": label, "total": review_counts.get(value, 0),
                     "share": round(review_counts.get(value, 0) / observation_total * 100, 1) if observation_total else 0}
                    for value, label in Observation.Status.choices]

    farms = farm_report_rows(today, since, harvest_entries, latest_yield_by_farm)

    return render(request, "field/reports.html", {
        **admin.site.each_context(request),
        "title": "Reports",
        "today": today,
        "since": since,
        "activity_window": ACTIVITY_WINDOW,
        "farm_count": len(farms),
        "total_area": Farm.objects.aggregate(total=Sum("area"))["total"],
        "crop_count": CropRecord.objects.count(),
        "growing_count": CropRecord.objects.filter(expected_harvest_date__gte=today).count(),
        "harvest_entries": harvest_entries.count(),
        "observation_total": observation_total,
        "plantings": plantings,
        "planting_chart": planting_chart,
        "harvests": harvests,
        "harvest_charts": harvest_charts,
        "crop_yields": crop_yields,
        "low_yields": low_yields,
        # Strip plot order: crops with measured yield first (most cycles first), sacks-only crops last.
        "yield_strips": sorted(crop_yields, key=lambda row: (-row["count"], row["crop_type"])),
        "yield_highlight": max((row for row in crop_yields if row["count"]), key=lambda row: row["count"], default=None),
        "low_yield_percent": round_for_display((1 - LOW_YIELD_SHARE) * 100),
        "outlook": outlook,
        "next_harvest": outlook[0] if outlook else None,
        "top_action": max(action_groups, key=lambda group: group["count"]) if any(g["count"] for g in action_groups) else None,
        "outlook_area": sum(crop.farm.area or 0 for crop in outlook),
        "outlook_missing_area": sum(not crop.farm.area for crop in outlook),
        "outlook_days": OUTLOOK_DAYS,
        "calendar_total": sum(month["total"] for month in calendar),
        "action_groups": action_groups,
        "action_total": sum(group["count"] for group in action_groups),
        "visit_due_days": VISIT_DUE_DAYS,
        "review_wait_days": REVIEW_WAIT_DAYS,
        "quality": data_quality(),
        "gps_accuracy_limit": GPS_ACCURACY_LIMIT_M,
        "calendar": calendar,
        "activity_chart": activity_chart,
        "activity_total": sum(activity_counts.values()),
        "review_split": review_split,
        "farms": farms,
    })
