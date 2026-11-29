from datetime import date, timedelta
from urllib.parse import urlencode
from uuid import UUID

from django.contrib import messages
from django.contrib.admin.views.decorators import staff_member_required
from django.core.exceptions import PermissionDenied
from django.core.paginator import Paginator
from django.db import transaction
from django.db.models import Count, Exists, OuterRef, Q, Subquery
from django.http import FileResponse, Http404
from django.shortcuts import get_object_or_404, redirect, render
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.http import require_http_methods

from .models import CropRecord, Farm, FieldActivity, Observation
from .reports import GPS_ACCURACY_LIMIT_M, OUTLOOK_DAYS


PER_PAGE = 20


def located_farm_points(growing, outlook_end):
    next_crop = growing.filter(farm_id=OuterRef("pk")).order_by("expected_harvest_date", "pk")
    farms = (
        Farm.objects.filter(latitude__isnull=False, longitude__isnull=False)
        .select_related("operator")
        .annotate(
            current_crop=Subquery(next_crop.values("crop_type")[:1]),
            harvest_date=Subquery(next_crop.values("expected_harvest_date")[:1]),
        )
    )
    points = []
    for farm in farms:
        accuracy = farm.location_accuracy
        operator = farm.operator
        points.append({
            "id": str(farm.pk),
            "name": farm.name,
            "lat": float(farm.latitude),
            "lng": float(farm.longitude),
            "accuracy": float(accuracy) if accuracy is not None else None,
            "trusted": accuracy is not None and accuracy <= GPS_ACCURACY_LIMIT_M,
            "operator": (operator.get_full_name() or operator.get_username()) if operator else None,
            "area": str(farm.area) if farm.area is not None else None,
            "crop": farm.current_crop,
            "harvest_date": farm.harvest_date.isoformat() if farm.harvest_date else None,
            "harvest_soon": farm.harvest_date is not None and farm.harvest_date <= outlook_end,
            "admin_url": reverse("admin:field_farm_change", args=[farm.pk]),
        })
    return points


@staff_member_required
@require_http_methods(["GET", "POST"])
def overview(request):
    if request.method == "POST":
        return review(request)
    if not request.user.is_superuser:
        raise PermissionDenied
    today = timezone.localdate()
    pending = Observation.objects.filter(review_status=Observation.Status.PENDING)
    oldest = pending.order_by("observed_on").values_list("observed_on", flat=True).first()
    growing = CropRecord.objects.filter(expected_harvest_date__gte=today)
    outlook_end = today + timedelta(days=OUTLOOK_DAYS)
    due_soon = growing.filter(expected_harvest_date__lte=outlook_end)
    farm_points = located_farm_points(growing, outlook_end)
    farm_count = Farm.objects.count()
    harvested = FieldActivity.objects.filter(activity_type=FieldActivity.Type.HARVEST, crop_record=OuterRef("pk"))
    overdue = (CropRecord.objects.filter(expected_harvest_date__lt=today).exclude(Exists(harvested))
               .select_related("farm").order_by("expected_harvest_date"))
    unassigned = Farm.objects.filter(operator__isnull=True).order_by("name")
    upcoming = list(growing.select_related("farm").order_by("expected_harvest_date", "farm__name", "id")[:6])
    for crop in upcoming:
        crop.days_left = (crop.expected_harvest_date - today).days
    overdue_list = list(overdue[:4])
    for crop in overdue_list:
        crop.days_late = (today - crop.expected_harvest_date).days
    return render(request, "field/overview.html", {
        "farm_count": farm_count,
        "farm_points": farm_points,
        "farms_without_location": farm_count - len(farm_points),
        "gps_accuracy_limit": GPS_ACCURACY_LIMIT_M,
        "crop_count": CropRecord.objects.count(),
        "activity_count": FieldActivity.objects.count(),
        "pending_count": pending.count(),
        "oldest_wait": (today - oldest).days if oldest else None,
        "correction_count": Observation.objects.filter(review_status=Observation.Status.CORRECTION).count(),
        "growing_count": growing.count(),
        "growing_farms": growing.values("farm").distinct().count(),
        "due_soon_count": due_soon.count(),
        "next_due": due_soon.order_by("expected_harvest_date").values_list("expected_harvest_date", flat=True).first(),
        "pending_records": pending.select_related("farm", "author", "crop_record").order_by("observed_on", "id")[:5],
        "upcoming_harvests": upcoming,
        "recent_activities": FieldActivity.objects.select_related("farm", "author", "crop_record")
            .order_by("-performed_on", "-id")[:6],
        "overdue_count": overdue.count(),
        "overdue_harvests": overdue_list,
        "unassigned_count": unassigned.count(),
        "unassigned_farms": unassigned[:4],
        "today": today,
    })


@transaction.atomic
def record_decision(request):
    try:
        record_id = UUID(request.POST.get("id", ""))
    except ValueError as error:
        raise Http404 from error
    record = get_object_or_404(Observation.objects.select_for_update(), pk=record_id)
    decision = request.POST.get("decision")
    note = request.POST.get("note", "").strip()
    if str(record.version) != request.POST.get("version") or record.review_status != Observation.Status.PENDING:
        return record, "This observation has changed. Review its latest version."
    if decision == Observation.Status.CORRECTION and not note:
        return record, "Enter a correction note for the enumerator."
    if decision not in (Observation.Status.APPROVED, Observation.Status.CORRECTION):
        return record, "Choose approve or request correction."

    record.review_status = decision
    record.correction_note = note if decision == Observation.Status.CORRECTION else ""
    record.version += 1
    record.save(update_fields=["review_status", "correction_note", "version"])
    messages.success(request, "Observation approved." if decision == Observation.Status.APPROVED
                     else "Correction requested.")
    return record, ""


def parse_id(value):
    try:
        return UUID(value or "")
    except ValueError:
        return None


def queue_order(query):
    return query.order_by("observed_on", "id")


def queue_steps(queue, record):
    """Where an observation sits in its queue and its neighbours, for stepping through it on a phone."""
    if not queue.filter(pk=record.pk).exists():
        return {}
    before = queue.filter(Q(observed_on__lt=record.observed_on) | Q(observed_on=record.observed_on, id__lt=record.id))
    after = queue.filter(Q(observed_on__gt=record.observed_on) | Q(observed_on=record.observed_on, id__gt=record.id))
    previous, following = before.last(), after.first()
    return {"position": before.count() + 1,
            "previous_id": previous and previous.pk, "next_id": following and following.pk}


@staff_member_required
@require_http_methods(["GET", "POST"])
def review(request):
    """Two-pane queue: the list of one status on the left, the open observation on the right.

    After a decision the reviewer lands on the next observation in the same queue, so a run of
    approvals is one click each.
    """
    if not request.user.is_superuser:
        raise PermissionDenied

    status = request.GET.get("status", Observation.Status.PENDING)
    if status not in Observation.Status.values:
        status = Observation.Status.PENDING
    search = request.GET.get("q", "").strip()[:200]
    query = Observation.objects.all()
    try:
        observed_before = date.fromisoformat(request.GET.get("observed_before", ""))
    except ValueError:
        observed_before = None
    if observed_before:
        query = query.filter(observed_on__lt=observed_before)
    if search:
        query = query.filter(
            Q(farm__name__icontains=search) | Q(crop_record__crop_type__icontains=search)
            | Q(author__username__icontains=search) | Q(author__first_name__icontains=search)
            | Q(author__last_name__icontains=search) | Q(condition__icontains=search)
            | Q(issues__icontains=search) | Q(notes__icontains=search)
        )
    queue = queue_order(query.filter(review_status=status)).select_related("farm", "author", "crop_record")
    page_number = request.GET.get("page")
    open_id = parse_id(request.GET.get("open"))
    failed_record = None
    error = ""
    if request.method == "POST":
        failed_record, error = record_decision(request)
        if not error:
            following = queue.filter(
                Q(observed_on__gt=failed_record.observed_on)
                | Q(observed_on=failed_record.observed_on, id__gt=failed_record.id)
            ).exclude(pk=failed_record.pk).first() or queue.exclude(pk=failed_record.pk).first()
            # With a next item, leave the page out: the view opens whichever page holds it.
            params = {"status": status, "q": search, "page": None if following else page_number,
                      "open": following and following.pk, "observed_before": observed_before}
            suffix = urlencode({key: value for key, value in params.items() if value})
            return redirect(f"{reverse('review')}?{suffix}")

    selected = failed_record
    if selected is None and open_id:
        selected = queue.filter(pk=open_id).first()
        if selected and not page_number:
            # Open the list on the page that holds the selected observation.
            position = queue.filter(
                Q(observed_on__lt=selected.observed_on) | Q(observed_on=selected.observed_on, id__lt=selected.id)
            ).count()
            page_number = position // PER_PAGE + 1
    # An observation opened by id (or whose decision failed) replaces the list on phones.
    opened = selected is not None
    counts = {row["review_status"]: row["total"] for row in
              query.values("review_status").annotate(total=Count("id"))}
    page = Paginator(queue, PER_PAGE).get_page(page_number)
    if selected is None and page.object_list:
        selected = page.object_list[0]
    return render(request, "field/review.html", {
        "records": page,
        "opened": opened,
        **(queue_steps(queue, selected) if opened else {}),
        "selected": selected,
        "selected_status": status,
        "statuses": [(value, label, counts.get(value, 0)) for value, label in Observation.Status.choices],
        "search": search,
        "observed_before": observed_before,
        "failed_record": failed_record,
        "error": error,
        "attempted_note": request.POST.get("note", ""),
    })


@staff_member_required
def photo(request, record_id):
    if not request.user.is_superuser:
        raise PermissionDenied
    record = get_object_or_404(Observation, pk=record_id)
    if not record.photo:
        raise Http404
    return FileResponse(record.photo.open("rb"))
