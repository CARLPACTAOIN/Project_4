import os
import tempfile
from io import StringIO
from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.core.management import CommandError, call_command
from django.db import connection
from django.test import TestCase, override_settings
from django.urls import reverse

from .api import available
from .management.commands.seed_full_demo import uid
from .models import ActivityReceipt, CropRecord, Farm, FieldActivity, Observation

PASSWORD = "Harvest-test-7319"


def seed(name=None):
    output = StringIO()
    call_command("seed_full_demo", confirm_database=name or str(connection.settings_dict["NAME"]), stdout=output)
    return output.getvalue()


class SeedGuardTests(TestCase):
    def test_wrong_database_name_changes_nothing(self):
        with patch.dict(os.environ, PROJECT4_DEMO_PASSWORD=PASSWORD), self.assertRaises(CommandError):
            seed("another")
        self.assertFalse(Farm.objects.exists())

    def test_weak_password_changes_nothing(self):
        with patch.dict(os.environ, PROJECT4_DEMO_PASSWORD="demo"), self.assertRaises(CommandError):
            seed()
        self.assertFalse(get_user_model().objects.exists())

    def test_failure_removes_photos_and_records(self):
        with tempfile.TemporaryDirectory() as media, override_settings(MEDIA_ROOT=media):
            with patch.dict(os.environ, PROJECT4_DEMO_PASSWORD=PASSWORD), \
                    patch.object(ActivityReceipt.objects, "bulk_create", side_effect=RuntimeError), \
                    self.assertRaises(RuntimeError):
                seed()
            self.assertEqual([name for _, _, names in os.walk(media) for name in names], [])
        self.assertFalse(Farm.objects.exists())


class SeedFullDemoTests(TestCase):
    @classmethod
    def setUpClass(cls):
        media = tempfile.TemporaryDirectory()
        cls.addClassCleanup(media.cleanup)
        cls.enterClassContext(override_settings(MEDIA_ROOT=media.name))
        super().setUpClass()

    @classmethod
    def setUpTestData(cls):
        with patch.dict(os.environ, PROJECT4_DEMO_PASSWORD=PASSWORD):
            seed()

    def login(self, username):
        response = self.client.post("/api/v1/auth/login/", {"username": username, "password": PASSWORD})
        self.assertEqual(response.status_code, 200)
        return {"Authorization": f"Bearer {response.json()['token']}"}

    def test_rerun_adds_nothing(self):
        def counts():
            return [model.objects.count() for model in (Farm, Observation, FieldActivity, get_user_model())]
        before = counts()
        self.assertIn("already present", seed())
        self.assertEqual(before, counts())

    def test_records_are_valid(self):
        for row in FieldActivity.objects.select_related("crop_record"):
            row.clean()
        for crop in CropRecord.objects.all():
            self.assertGreaterEqual(crop.expected_harvest_date, crop.planting_date)
        for row in Observation.objects.select_related("farm", "crop_record"):
            self.assertEqual((row.crop_record.farm_id, row.author_id), (row.farm_id, row.farm.enumerator_id))
            self.assertEqual(bool(row.correction_note), row.review_status == "needs_correction")
            self.assertEqual(row.version % 2, 1 if row.review_status == "pending_review" else 0)
        self.assertEqual(set(Observation.objects.values_list("review_status", flat=True)),
                         set(Observation.Status.values))

    def test_reports_are_populated(self):
        self.client.force_login(get_user_model().objects.get(username="demo.admin"))
        self.assertEqual(self.client.get(reverse("overview")).status_code, 200)
        context = self.client.get(reverse("reports")).context
        for group in context["action_groups"]:
            self.assertTrue(group["count"], group["title"])
        for key in ("low_yields", "outlook"):
            self.assertTrue(context[key], key)
        self.assertTrue(all(row["total"] for row in context["activity_chart"]))
        self.assertEqual(len(context["harvest_charts"]), 2)

    def test_phone_accounts_see_only_their_farms(self):
        for username in ("demo.ana.reyes", "demo.ramon.cruz"):
            user = get_user_model().objects.get(username=username)
            results = self.client.get("/api/v1/farms/", headers=self.login(username)).json()["results"]
            self.assertEqual(len(results), available(user).count())
            self.assertTrue(0 < len(results) < Farm.objects.count())

    def test_conflict_and_duplicate_can_be_demonstrated(self):
        record = Observation.objects.filter(review_status="needs_correction", version=2).first()
        headers = self.login(record.author.username)
        url = f"/api/v1/farms/{record.farm_id}/field-observations/"
        stale = self.client.patch(f"{url}{record.pk}/", {"change_id": str(uid("stale")), "base_version": 1},
                                  content_type="application/json", headers=headers)
        self.assertEqual((stale.status_code, stale.json()["code"]), (409, "version_conflict"))
        before = Observation.objects.count()
        repeat = self.client.post(url, {"change_id": str(uid("change", record.pk, 1)), "id": str(record.pk)},
                                  content_type="application/json", headers=headers)
        self.assertEqual((repeat.status_code, repeat.json()["version"]), (201, 1))
        self.assertEqual(Observation.objects.count(), before)

    def test_photo_is_served(self):
        record = Observation.objects.exclude(photo="").select_related("author").first()
        response = self.client.get(f"/api/v1/farms/{record.farm_id}/field-observations/{record.pk}/photo/",
                                   headers=self.login(record.author.username))
        self.assertEqual(response.status_code, 200)
        self.assertTrue(b"".join(response.streaming_content).startswith(b"\xff\xd8"))
