import uuid

from django.conf import settings
from django.core.exceptions import ValidationError
from django.db import models


class Session(models.Model):
    digest = models.CharField(primary_key=True, max_length=64)
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    expires_at = models.DateTimeField()


class Farm(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4)
    name = models.CharField(max_length=120)
    enumerator = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT, related_name="enumerated_farms")
    operator = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT, related_name="operated_farms", null=True, blank=True)
    area = models.DecimalField(max_digits=12, decimal_places=3, null=True, blank=True)
    latitude = models.DecimalField(max_digits=9, decimal_places=6, null=True, blank=True)
    longitude = models.DecimalField(max_digits=9, decimal_places=6, null=True, blank=True)
    location_accuracy = models.DecimalField(max_digits=7, decimal_places=1, null=True, blank=True)

    class Meta:
        # Unknown (null) values are allowed; recorded ones must be plausible.
        constraints = [
            models.CheckConstraint(condition=models.Q(area__gt=0), name="farm_area_positive",
                                   violation_error_message="Farm area must be greater than zero."),
            models.CheckConstraint(condition=models.Q(latitude__gte=-90, latitude__lte=90), name="farm_latitude_range",
                                   violation_error_message="Latitude must be between -90 and 90."),
            models.CheckConstraint(condition=models.Q(longitude__gte=-180, longitude__lte=180), name="farm_longitude_range",
                                   violation_error_message="Longitude must be between -180 and 180."),
            models.CheckConstraint(condition=models.Q(location_accuracy__gte=0), name="farm_accuracy_not_negative",
                                   violation_error_message="GPS accuracy cannot be negative."),
        ]

    def __str__(self):
        return self.name


class CropRecord(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4)
    farm = models.ForeignKey(Farm, on_delete=models.PROTECT)
    crop_type = models.CharField(max_length=120)
    variety = models.CharField(max_length=120)
    planting_date = models.DateField()
    expected_harvest_date = models.DateField()
    version = models.PositiveIntegerField(default=1)

    class Meta:
        constraints = [models.CheckConstraint(
            condition=models.Q(expected_harvest_date__gte=models.F("planting_date")), name="crop_harvest_after_planting",
            violation_error_message="Expected harvest must be on or after planting.",
        )]

    def __str__(self):
        return f"{self.crop_type} ({self.variety})"


class Observation(models.Model):
    class Status(models.TextChoices):
        PENDING = "pending_review", "Pending Review"
        CORRECTION = "needs_correction", "Needs Correction"
        APPROVED = "approved", "Approved"

    id = models.UUIDField(primary_key=True)
    farm = models.ForeignKey(Farm, on_delete=models.PROTECT)
    author = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT)
    crop_record = models.ForeignKey(CropRecord, on_delete=models.PROTECT, null=True, blank=True)
    observed_on = models.DateField()
    condition = models.CharField(max_length=160)
    issues = models.TextField(blank=True)
    notes = models.TextField(blank=True)
    photo = models.ImageField(upload_to="observations/%Y/%m/", blank=True)
    review_status = models.CharField(max_length=20, choices=Status, default=Status.PENDING)
    correction_note = models.TextField(blank=True)
    version = models.PositiveIntegerField(default=1)

    class Meta:
        constraints = [models.CheckConstraint(
            condition=models.Q(review_status__in=["pending_review", "needs_correction", "approved"]),
            name="observation_status_valid",
        )]


class Receipt(models.Model):
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    change_id = models.UUIDField()
    observation = models.ForeignKey(Observation, on_delete=models.CASCADE)
    version = models.PositiveIntegerField()
    http_status = models.PositiveSmallIntegerField()

    class Meta:
        constraints = [models.UniqueConstraint(fields=["user", "change_id"], name="unique_user_change")]


class CropReceipt(models.Model):
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    change_id = models.UUIDField()
    crop = models.ForeignKey(CropRecord, on_delete=models.CASCADE)
    version = models.PositiveIntegerField()

    class Meta:
        constraints = [models.UniqueConstraint(fields=["user", "change_id"], name="unique_crop_change")]


class FieldActivity(models.Model):
    class Type(models.TextChoices):
        LAND_PREPARATION = "land_preparation", "Land preparation"
        PLANTING = "planting", "Planting"
        FERTILIZATION = "fertilization", "Fertilization"
        IRRIGATION = "irrigation", "Irrigation"
        HARVEST = "harvest", "Harvest"

    class Unit(models.TextChoices):
        KILOGRAMS = "kg", "Kilograms"
        SACKS = "sacks", "Sacks"

    id = models.UUIDField(primary_key=True)
    farm = models.ForeignKey(Farm, on_delete=models.PROTECT)
    author = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT)
    performed_on = models.DateField()
    activity_type = models.CharField(max_length=20, choices=Type)
    crop_record = models.ForeignKey(CropRecord, on_delete=models.PROTECT, null=True, blank=True)
    quantity = models.DecimalField(max_digits=12, decimal_places=3, null=True, blank=True)
    unit = models.CharField(max_length=5, choices=Unit, null=True, blank=True)
    version = models.PositiveIntegerField(default=1)

    class Meta:
        verbose_name_plural = "field activities"
        constraints = [
            models.CheckConstraint(
                condition=models.Q(activity_type__in=[
                    "land_preparation", "planting", "fertilization", "irrigation", "harvest",
                ]),
                name="field_activity_type_valid",
            ),
            models.CheckConstraint(
                condition=(
                    models.Q(
                        activity_type="harvest", crop_record__isnull=False,
                        quantity__isnull=False, quantity__gt=0,
                        unit__isnull=False, unit__in=["kg", "sacks"],
                    )
                    | (~models.Q(activity_type="harvest") & models.Q(
                        crop_record__isnull=True, quantity__isnull=True, unit__isnull=True,
                    ))
                ),
                name="field_activity_harvest_fields_valid",
            ),
        ]

    def clean(self):
        errors = {}
        if self.activity_type == self.Type.HARVEST:
            if not self.crop_record_id:
                errors["crop_record"] = "Select a crop record for the harvest."
            elif self.crop_record.farm_id != self.farm_id:
                errors["crop_record"] = "Crop record must belong to the same farm."
            if self.quantity is None or self.quantity <= 0:
                errors["quantity"] = "Enter a positive harvest quantity."
            if not self.unit:
                errors["unit"] = "Select kilograms or sacks."
        else:
            for field in ("crop_record_id", "quantity", "unit"):
                if getattr(self, field) is not None:
                    errors[field.removesuffix("_id")] = "This field is only used for harvests."
        if errors:
            raise ValidationError(errors)

    def __str__(self):
        return f"{self.get_activity_type_display()} · {self.performed_on}"


class ActivityReceipt(models.Model):
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    change_id = models.UUIDField()
    activity = models.ForeignKey(FieldActivity, on_delete=models.CASCADE)
    version = models.PositiveIntegerField()
    http_status = models.PositiveSmallIntegerField()

    class Meta:
        constraints = [models.UniqueConstraint(fields=["user", "change_id"], name="unique_activity_change")]
