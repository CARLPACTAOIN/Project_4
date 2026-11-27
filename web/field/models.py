import uuid

from django.conf import settings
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
