from django.contrib.auth import get_user_model
from django.db import transaction
from django.http import FileResponse
from rest_framework.exceptions import MethodNotAllowed
from rest_framework import serializers
from rest_framework.pagination import PageNumberPagination
from rest_framework.response import Response

from .auth import MobileView, role
from .models import CropReceipt, CropRecord, Farm, Observation, Receipt
from django.db.models.deletion import ProtectedError
from decimal import Decimal


def error(code, message, status, **extra):
    return Response({"code": code, "message": message, **extra}, status=status)


def available(user):
    farms = Farm.objects.order_by("name", "id")
    if user.is_superuser:
        return farms
    if role(user) == "Field Enumerator":
        return farms.filter(enumerator=user)
    if role(user) == "Farm Operator":
        return farms.filter(operator=user)
    return farms.none()


def filtered(request, records, **parameters):
    """Apply the listed query parameters; blank or absent ones do not filter."""
    for parameter, lookup in parameters.items():
        if value := request.query_params.get(parameter, "").replace("\x00", ""):
            records = records.filter(**{lookup: value})
    return records


def allow(method, valid):
    """Views serve both a list and a record URL; reject methods the URL does not support."""
    if not valid:
        raise MethodNotAllowed(method)


def page(request, records, fields=None):
    pager = PageNumberPagination()
    pager.page_size = 50
    results = pager.paginate_queryset(records, request)
    return pager.get_paginated_response(fields(results, many=True).data if fields else results)


class Scope(MobileView):
    def get(self, request):
        return Response({"farm_ids": list(available(request.user).values_list("id", flat=True))})


def person(user):
    return (user.get_full_name() or user.username) if user else None


class FarmFields(serializers.ModelSerializer):
    id = serializers.UUIDField()
    area = serializers.DecimalField(max_digits=12, decimal_places=3, min_value=Decimal("0.001"))
    latitude = serializers.DecimalField(max_digits=9, decimal_places=6, min_value=-90, max_value=90)
    longitude = serializers.DecimalField(max_digits=9, decimal_places=6, min_value=-180, max_value=180)
    location_accuracy = serializers.DecimalField(
        max_digits=7, decimal_places=1, min_value=Decimal("0"), required=False, allow_null=True,
    )
    # People are assigned by administrators in the web app; the phone only shows them.
    operator_name = serializers.SerializerMethodField()
    enumerator_name = serializers.SerializerMethodField()

    class Meta:
        model = Farm
        fields = ["id", "name", "area", "latitude", "longitude", "location_accuracy",
                  "operator_name", "enumerator_name"]

    def get_operator_name(self, farm):
        return person(farm.operator)

    def get_enumerator_name(self, farm):
        return person(getattr(farm, "enumerator", None))


class Farms(MobileView):
    def get(self, request, farm_id=None):
        records = available(request.user).select_related("operator", "enumerator")
        if not farm_id:
            records = filtered(request, records, search="name__icontains")
        if farm_id:
            farm = records.filter(pk=farm_id).first()
            return Response(FarmFields(farm).data) if farm else error("farm_access_lost", "Farm access has changed.", 403)
        return page(request, records, FarmFields)

    @transaction.atomic
    def post(self, request, farm_id=None):
        allow("POST", not farm_id)
        get_user_model().objects.select_for_update().get(pk=request.user.pk)
        if role(request.user) != "Field Enumerator":
            return error("forbidden", "Only enumerators can register farms.", 403)
        fields = FarmFields(data=request.data)
        if not fields.is_valid():
            return error("validation_error", "Check the farm details.", 400, fields=fields.errors)
        existing = Farm.objects.filter(pk=fields.validated_data["id"]).first()
        if existing:
            if existing.enumerator_id != request.user.pk:
                return error("farm_access_lost", "Farm access has changed.", 403)
            if existing.enumerator_id == request.user.pk and all(getattr(existing, key) == value for key, value in fields.validated_data.items()):
                return Response(FarmFields(existing).data, status=200)
            return error("validation_error", "Farm ID already exists.", 400)
        return Response(FarmFields(fields.save(enumerator=request.user)).data, status=201)

    @transaction.atomic
    def patch(self, request, farm_id=None):
        allow("PATCH", farm_id)
        farm = available(request.user).select_for_update().filter(pk=farm_id).first()
        if not farm:
            return error("farm_access_lost", "Farm access has changed.", 403)
        if role(request.user) != "Field Enumerator":
            return error("forbidden", "Only the assigned enumerator can edit farms.", 403)
        fields = FarmFields(farm, data=request.data, partial=True)
        if not fields.is_valid():
            return error("validation_error", "Check the farm details.", 400, fields=fields.errors)
        if "id" in fields.validated_data and fields.validated_data["id"] != farm.id:
            return error("validation_error", "Farm ID cannot change.", 400)
        return Response(FarmFields(fields.save()).data)

    def delete(self, request, farm_id=None):
        allow("DELETE", farm_id)
        if not request.user.is_superuser:
            return error("forbidden", "Only administrators can delete farms.", 403)
        farm = Farm.objects.filter(pk=farm_id).first()
        if not farm:
            return error("record_not_found", "Farm unavailable.", 404)
        try:
            farm.delete()
        except ProtectedError:
            return error("record_in_use", "Remove dependent records first.", 409)
        return Response(status=204)


class CropFields(serializers.ModelSerializer):
    id = serializers.UUIDField()

    class Meta:
        model = CropRecord
        fields = ["id", "crop_type", "variety", "planting_date", "expected_harvest_date", "version"]
        read_only_fields = ["version"]

    def validate(self, data):
        planting = data.get("planting_date", getattr(self.instance, "planting_date", None))
        harvest = data.get("expected_harvest_date", getattr(self.instance, "expected_harvest_date", None))
        if planting and harvest and harvest < planting:
            raise serializers.ValidationError({"expected_harvest_date": "Harvest date must be on or after planting."})
        return data


class Crops(MobileView):
    def get(self, request, farm_id, record_id=None):
        if not available(request.user).filter(pk=farm_id).exists():
            return error("farm_access_lost", "Farm access has changed.", 403)
        records = CropRecord.objects.filter(farm_id=farm_id).order_by("planting_date", "id")
        if record_id:
            record = records.filter(pk=record_id).first()
            return Response(CropFields(record).data) if record else error("record_not_found", "Crop record unavailable.", 404)
        return page(request, filtered(request, records, search="crop_type__icontains"), CropFields)

    def post(self, request, farm_id, record_id=None):
        allow("POST", not record_id)
        return self.write(request, farm_id)

    def patch(self, request, farm_id, record_id=None):
        allow("PATCH", record_id)
        return self.write(request, farm_id, record_id)

    @transaction.atomic
    def write(self, request, farm_id, record_id=None):
        farm = available(request.user).select_for_update().filter(pk=farm_id).first()
        if not farm:
            return error("farm_access_lost", "Farm access has changed.", 403)
        if role(request.user) != "Field Enumerator":
            return error("forbidden", "Only the assigned enumerator can edit crop records.", 403)
        envelope = Change(data=request.data)
        if not envelope.is_valid():
            return error("validation_error", "Check the submission.", 400, fields=envelope.errors)
        change = envelope.validated_data
        target = record_id or change.get("id")
        receipt = CropReceipt.objects.select_related("crop").filter(user=request.user, change_id=change["change_id"]).first()
        if receipt:
            if receipt.crop_id != target or receipt.crop.farm_id != farm_id:
                return error("validation_error", "The change ID belongs to another submission.", 400)
            return Response({"id": receipt.crop_id, "version": receipt.version})
        record = CropRecord.objects.select_for_update().filter(pk=record_id, farm=farm).first() if record_id else None
        if record and change.get("base_version") != record.version:
            return error("version_conflict", "This crop record changed. Review the latest version.", 409, current=CropFields(record).data)
        if record_id and not record:
            return error("record_not_found", "Crop record unavailable.", 404)
        fields = CropFields(record, data=request.data, partial=bool(record))
        if not fields.is_valid():
            return error("validation_error", "Check the crop details.", 400, fields=fields.errors)
        if record and "id" in fields.validated_data and fields.validated_data["id"] != record.id:
            return error("validation_error", "Crop record ID cannot change.", 400)
        if not record and CropRecord.objects.filter(pk=fields.validated_data["id"]).exists():
            existing = CropRecord.objects.get(pk=fields.validated_data["id"])
            if existing.farm_id == farm.id and all(getattr(existing, key) == value for key, value in fields.validated_data.items()):
                return Response(CropFields(existing).data)
            return error("validation_error", "Crop record ID already exists.", 400)
        saved = fields.save(farm=farm, version=record.version + 1 if record else 1)
        CropReceipt.objects.create(user=request.user, change_id=change["change_id"], crop=saved, version=saved.version)
        return Response(CropFields(saved).data, status=200 if record else 201)

    def delete(self, request, farm_id, record_id=None):
        allow("DELETE", record_id)
        if not request.user.is_superuser:
            return error("forbidden", "Only administrators can delete crop records.", 403)
        record = CropRecord.objects.filter(pk=record_id, farm_id=farm_id).first()
        if not record:
            return error("record_not_found", "Crop record unavailable.", 404)
        try:
            record.delete()
        except ProtectedError:
            return error("record_in_use", "Remove dependent records first.", 409)
        return Response(status=204)


class Fields(serializers.ModelSerializer):
    photo = serializers.ImageField(required=False, write_only=True)
    has_photo = serializers.SerializerMethodField()

    class Meta:
        model = Observation
        fields = ["id", "observed_on", "condition", "issues", "notes", "photo", "has_photo", "crop_record", "author_id", "review_status", "correction_note", "version"]
        read_only_fields = ["id", "author_id", "review_status", "correction_note", "version"]

    def validate_crop_record(self, crop):
        farm_id = self.context.get("farm_id")
        if crop and crop.farm_id != farm_id:
            raise serializers.ValidationError("Crop record must belong to the same farm.")
        return crop

    def get_has_photo(self, record):
        return bool(record.photo)


class Change(serializers.Serializer):
    change_id = serializers.UUIDField()
    id = serializers.UUIDField(required=False)
    base_version = serializers.IntegerField(min_value=1, required=False)


class Observations(MobileView):
    def get(self, request, farm_id, record_id=None):
        if not available(request.user).filter(pk=farm_id).exists():
            return error("farm_access_lost", "Farm access has changed.", 403)
        records = Observation.objects.filter(farm_id=farm_id).order_by("-observed_on", "id")
        if record_id:
            record = records.filter(pk=record_id).first()
            return Response(Fields(record).data) if record else error("record_not_found", "Observation unavailable.", 404)
        return page(request, filtered(request, records, status="review_status", search="condition__icontains"), Fields)

    def post(self, request, farm_id, record_id=None):
        if record_id:
            raise MethodNotAllowed("POST")
        return self.write(request, farm_id)

    def patch(self, request, farm_id, record_id=None):
        if not record_id:
            raise MethodNotAllowed("PATCH")
        return self.write(request, farm_id, record_id)

    @transaction.atomic
    def write(self, request, farm_id, record_id=None):
        get_user_model().objects.select_for_update().get(pk=request.user.pk)
        if not available(request.user).select_for_update().filter(pk=farm_id).first():
            return error("farm_access_lost", "Farm access has changed.", 403)
        if role(request.user) != "Field Enumerator":
            return error("forbidden", "Only the assigned enumerator may submit observations.", 403)
        envelope = Change(data=request.data)
        if not envelope.is_valid():
            return error("validation_error", "Check the submission.", 400, fields=envelope.errors)
        data = envelope.validated_data
        target = record_id or data.get("id")
        receipt = Receipt.objects.select_related("observation").filter(user=request.user, change_id=data["change_id"]).first()
        if receipt:
            if receipt.observation_id != target or receipt.observation.farm_id != farm_id or receipt.http_status != (200 if record_id else 201):
                return error("validation_error", "The change ID belongs to another submission.", 400, fields={"change_id": ["The change ID belongs to another submission."]})
            return self.ack(receipt)
        record = None
        if record_id:
            record = Observation.objects.select_for_update().filter(pk=record_id, farm_id=farm_id).first()
            if not record:
                return error("record_not_found", "Observation unavailable.", 404)
            if record.author_id != request.user.pk:
                return error("forbidden", "Only the author can edit this observation.", 403)
            if "base_version" not in data:
                return error("validation_error", "The saved version is required.", 400, fields={"base_version": ["The saved version is required."]})
            if record.version != data["base_version"]:
                return error("version_conflict", "This observation changed.", 409, current=Fields(record).data)
            if record.review_status != Observation.Status.CORRECTION:
                return error("forbidden", "This observation is locked for review.", 403)
        elif not target or Observation.objects.filter(pk=target).exists():
            return error("validation_error", "Provide a new observation ID.", 400, fields={"id": ["Provide a new observation ID."]})
        fields = Fields(record, data=request.data, partial=bool(record), context={"farm_id": farm_id})
        if not fields.is_valid():
            return error("validation_error", "Check the highlighted fields.", 400, fields=fields.errors)
        try:
            saved = fields.save(id=target, farm_id=farm_id, author=request.user, version=record.version+1 if record else 1,
                                review_status=Observation.Status.PENDING, correction_note="")
        except OSError:
            transaction.set_rollback(True)
            return error("photo_unavailable", "Photo could not be stored. Retry the upload.", 503)
        receipt = Receipt.objects.create(user=request.user, observation=saved, change_id=data["change_id"],
                                         version=saved.version, http_status=200 if record else 201)
        return self.ack(receipt)

    def ack(self, receipt):
        return Response({"change_id": receipt.change_id, "record_id": receipt.observation_id, "version": receipt.version}, status=receipt.http_status)


class ObservationPhoto(MobileView):
    """The stored photo of one observation, for anyone who can see the farm."""

    def get(self, request, farm_id, record_id):
        if not available(request.user).filter(pk=farm_id).exists():
            return error("farm_access_lost", "Farm access has changed.", 403)
        record = Observation.objects.filter(pk=record_id, farm_id=farm_id).first()
        if not record:
            return error("record_not_found", "Observation unavailable.", 404)
        if not record.photo:
            return error("record_not_found", "This observation has no photo.", 404)
        return FileResponse(record.photo.open("rb"))
