import uuid

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group
from django.test import TestCase
from rest_framework.test import APIClient

from .models import CropRecord, Farm, FieldActivity


class ActivityWorkflow(TestCase):
    @classmethod
    def setUpTestData(cls):
        users = get_user_model().objects
        cls.admin = users.create_superuser("reviewer", password="test-password")
        cls.enumerator = users.create_user("collector", password="test-password")
        cls.operator = users.create_user("operator", password="test-password")
        cls.other_operator = users.create_user("other", password="test-password")
        cls.enumerator.groups.add(Group.objects.create(name="Field Enumerator"))
        operators = Group.objects.create(name="Farm Operator")
        operators.user_set.add(cls.operator, cls.other_operator)
        cls.farm = Farm.objects.create(
            name="Sample Farm", enumerator=cls.enumerator, operator=cls.operator,
        )
        cls.other_farm = Farm.objects.create(
            name="Other Farm", enumerator=cls.enumerator, operator=cls.other_operator,
        )
        cls.crop = cls.plant(cls.farm, "Rice")

    @staticmethod
    def plant(farm, crop_type):
        return CropRecord.objects.create(
            farm=farm, crop_type=crop_type, variety="Sample",
            planting_date="2026-03-01", expected_harvest_date="2026-07-01",
        )

    def api_for(self, user):
        client = APIClient()
        login = client.post(
            "/api/v1/auth/login/", {"username": user.username, "password": "test-password"},
        )
        self.assertEqual(login.status_code, 200)
        client.credentials(HTTP_AUTHORIZATION=f"Bearer {login.data['token']}")
        return client

    def setUp(self):
        self.api = self.api_for(self.operator)
        self.farm_url = f"/api/v1/farms/{self.farm.id}/"
        self.url = self.farm_url + "field-activities/"

    def submit(self, **fields):
        return {
            "id": str(uuid.uuid4()), "change_id": str(uuid.uuid4()),
            "performed_on": "2026-07-01", "activity_type": "irrigation", **fields,
        }

    def test_harvest_replay_appears_once_in_log_and_report(self):
        payload = self.submit(
            activity_type="harvest", crop_record=str(self.crop.id), quantity="12.500", unit="kg",
        )
        result = self.api.post(self.url, payload, format="json")
        self.assertEqual(result.status_code, 201, result.content)
        self.assertEqual(result.json(), {
            "change_id": payload["change_id"], "record_id": payload["id"], "version": 1,
        })
        replay = self.api.post(self.url, payload, format="json")
        self.assertEqual(replay.status_code, 201)
        self.assertEqual(replay.json(), result.json())

        activities = self.api.get(self.url).json()
        self.assertEqual(activities["count"], 1)
        self.assertEqual(activities["results"][0]["id"], payload["id"])
        self.assertEqual(activities["results"][0]["author_id"], self.operator.pk)

        self.plant(self.farm, "Rice")
        self.plant(self.other_farm, "Corn")
        sacks = self.submit(
            activity_type="harvest", crop_record=str(self.crop.id), quantity="3", unit="sacks",
        )
        self.assertEqual(self.api.post(self.url, sacks, format="json").status_code, 201)
        self.client.force_login(self.admin)
        report = self.client.get("/reports/")
        self.assertEqual(report.status_code, 200)
        self.assertContains(report, "registered farm")
        self.assertEqual(report.context["farm_count"], 2)
        self.assertEqual(
            list(report.context["plantings"].values_list("crop_type", "total")),
            [("Corn", 1), ("Rice", 2)],
        )
        self.assertEqual(
            [(row["crop_record__crop_type"], row["unit"], str(row["total"].normalize()))
             for row in report.context["harvests"]],
            [("Rice", "kg", "12.5"), ("Rice", "sacks", "3")],
        )
        # Quantities render without padded decimals ("12.500 kg" reads like twelve thousand).
        self.assertContains(report, "12.5 kg")
        self.assertContains(report, "3 sacks")
        self.assertNotContains(report, "12.500")
        overview = self.client.get("/")
        self.assertEqual(overview.context["activity_count"], FieldActivity.objects.count())

    def test_validation_permissions_conflicts_and_deletion(self):
        other_crop = self.plant(self.other_farm, "Corn")
        for fields in [
            {"activity_type": "unknown"},
            {"activity_type": "harvest"},
            {"activity_type": "harvest", "crop_record": str(other_crop.id), "quantity": "2", "unit": "kg"},
            {"activity_type": "harvest", "crop_record": str(self.crop.id), "quantity": "0", "unit": "kg"},
            {"activity_type": "harvest", "crop_record": str(self.crop.id), "quantity": "2", "unit": "tonnes"},
        ]:
            self.assertEqual(self.api.post(self.url, self.submit(**fields), format="json").status_code, 400)
        payload = self.submit()
        self.assertEqual(self.api.post(self.url, payload, format="json").status_code, 201)
        detail = self.url + payload["id"] + "/"
        edit = {"change_id": str(uuid.uuid4()), "base_version": 1, "activity_type": "planting"}
        self.assertEqual(self.api.patch(detail, edit, format="json").status_code, 200)
        stale = self.api.patch(detail, dict(edit, change_id=str(uuid.uuid4())), format="json")
        self.assertEqual(stale.status_code, 409)
        self.assertEqual(stale.data["current"]["activity_type"], "planting")
        self.assertEqual(self.api.delete(detail).status_code, 403)
        self.assertEqual(self.api_for(self.enumerator).post(self.url, self.submit(), format="json").status_code, 403)
        self.assertEqual(self.api_for(self.other_operator).get(self.url).status_code, 403)
        self.farm.operator = self.other_operator
        self.farm.save()
        other = self.api_for(self.other_operator)
        self.assertEqual(other.patch(detail, dict(edit, base_version=2), format="json").status_code, 403)
        self.assertEqual(self.api.get(self.url).status_code, 403)
        admin = self.api_for(self.admin)
        self.assertEqual(admin.delete(self.farm_url + "crops/" + str(self.crop.id) + "/").status_code, 204)
        self.assertEqual(admin.delete(self.farm_url).status_code, 409)
        self.assertEqual(admin.delete(detail).status_code, 204)
