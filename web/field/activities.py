from django.contrib.auth import get_user_model
from django.core.exceptions import ValidationError
from django.db import IntegrityError, transaction
from rest_framework import serializers
from rest_framework.exceptions import MethodNotAllowed
from rest_framework.response import Response

from .api import Change, available, error, filtered, page
from .auth import MobileView, role
from .models import ActivityReceipt, FieldActivity


class ActivityFields(serializers.ModelSerializer):
    class Meta:
        model = FieldActivity
        fields = [
            "id", "performed_on", "activity_type", "crop_record",
            "quantity", "unit", "author_id", "version",
        ]
        read_only_fields = ["id", "author_id", "version"]

    def validate(self, data):
        activity_type = data.get("activity_type", getattr(self.instance, "activity_type", None))
        harvest_fields = ("crop_record", "quantity", "unit")
        if "activity_type" in data and activity_type != FieldActivity.Type.HARVEST:
            for field in harvest_fields:
                data.setdefault(field, None)
        activity = FieldActivity(
            farm_id=self.context["farm_id"],
            activity_type=activity_type,
            **{field: data.get(field, getattr(self.instance, field, None)) for field in harvest_fields},
        )
        try:
            activity.clean()
        except ValidationError as exc:
            raise serializers.ValidationError(exc.message_dict)
        return data


class Activities(MobileView):
    def get(self, request, farm_id, record_id=None):
        if not available(request.user).filter(pk=farm_id).exists():
            return error("farm_access_lost", "Farm access has changed.", 403)
        records = FieldActivity.objects.filter(farm_id=farm_id).order_by("-performed_on", "id")
        if record_id:
            record = records.filter(pk=record_id).first()
            if not record:
                return error("record_not_found", "Activity unavailable.", 404)
            return Response(ActivityFields(record).data)
        return page(request, filtered(request, records, type="activity_type"), ActivityFields)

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
        farm = available(request.user).select_for_update().filter(pk=farm_id).first()
        if not farm:
            return error("farm_access_lost", "Farm access has changed.", 403)
        if role(request.user) != "Farm Operator":
            return error("forbidden", "Only the assigned Farm Operator can record activities.", 403)

        envelope = Change(data=request.data)
        if not envelope.is_valid():
            return error("validation_error", "Check the submission.", 400, fields=envelope.errors)
        change = envelope.validated_data
        target = record_id or change.get("id")
        if target is None or ("id" in change and change["id"] != target):
            return error("validation_error", "Check the activity ID.", 400,
                         fields={"id": ["Provide the activity's permanent ID."]})

        receipt = ActivityReceipt.objects.select_related("activity").filter(
            user=request.user, change_id=change["change_id"],
        ).first()
        status = 200 if record_id else 201
        if receipt:
            if receipt.activity_id != target or receipt.activity.farm_id != farm_id or receipt.http_status != status:
                return error("validation_error", "Check the change ID.", 400,
                             fields={"change_id": ["The change ID belongs to another submission."]})
            return self.ack(receipt)

        record = None
        if record_id:
            record = FieldActivity.objects.select_for_update().filter(pk=record_id, farm=farm).first()
            if not record:
                return error("record_not_found", "Activity unavailable.", 404)
            if record.author_id != request.user.pk:
                return error("forbidden", "Only the author can edit this activity.", 403)
            if "base_version" not in change:
                return error("validation_error", "The saved version is required.", 400,
                             fields={"base_version": ["The saved version is required."]})
            if change["base_version"] != record.version:
                return error("version_conflict", "This activity changed.", 409,
                             current=ActivityFields(record).data)

        fields = ActivityFields(record, data=request.data, partial=record is not None,
                                context={"farm_id": farm_id})
        if not fields.is_valid():
            return error("validation_error", "Check the highlighted fields.", 400, fields=fields.errors)
        try:
            with transaction.atomic():
                saved = fields.save(
                    id=target, farm=farm, author=request.user, version=record.version + 1 if record else 1,
                )
        except IntegrityError:
            if record or not FieldActivity.objects.filter(pk=target).exists():
                raise
            return error("validation_error", "Check the activity ID.", 400,
                         fields={"id": ["This activity ID is already in use."]})
        receipt = ActivityReceipt.objects.create(
            user=request.user, activity=saved, change_id=change["change_id"],
            version=saved.version, http_status=status,
        )
        return self.ack(receipt)

    def delete(self, request, farm_id, record_id=None):
        if not record_id:
            raise MethodNotAllowed("DELETE")
        if not request.user.is_superuser:
            return error("forbidden", "Only administrators can delete activities.", 403)
        deleted, _ = FieldActivity.objects.filter(pk=record_id, farm_id=farm_id).delete()
        if not deleted:
            return error("record_not_found", "Activity unavailable.", 404)
        return Response(status=204)

    @staticmethod
    def ack(receipt):
        return Response({
            "change_id": receipt.change_id, "record_id": receipt.activity_id, "version": receipt.version,
        }, status=receipt.http_status)
