from django.contrib.admin.views.decorators import staff_member_required
from django.core.exceptions import PermissionDenied
from django.db import transaction
from django.http import FileResponse, Http404
from django.shortcuts import get_object_or_404, redirect, render
from django.views.decorators.http import require_http_methods

from .models import Observation


@staff_member_required
@require_http_methods(["GET", "POST"])
@transaction.atomic
def review(request):
    if not request.user.is_superuser:
        raise PermissionDenied
    message = ""
    if request.method == "POST":
        record = get_object_or_404(Observation.objects.select_for_update(), pk=request.POST["id"])
        decision = request.POST.get("decision")
        note = request.POST.get("note", "").strip()
        if str(record.version) != request.POST.get("version") or record.review_status != Observation.Status.PENDING:
            message = "This observation has changed. Review its latest version."
        elif decision == Observation.Status.CORRECTION and not note:
            message = "Enter a correction note for the enumerator."
        elif decision in [Observation.Status.APPROVED, Observation.Status.CORRECTION]:
            record.review_status = decision
            record.correction_note = note if decision == Observation.Status.CORRECTION else ""
            record.version += 1
            record.save(update_fields=["review_status", "correction_note", "version"])
            return redirect("review")
    records = Observation.objects.select_related("farm", "author").order_by("-observed_on", "id")
    return render(request, "field/review.html", {"records": records, "message": message})


@staff_member_required
def photo(request, record_id):
    if not request.user.is_superuser:
        raise PermissionDenied
    record = get_object_or_404(Observation, pk=record_id)
    if not record.photo:
        raise Http404
    return FileResponse(record.photo.open("rb"))

