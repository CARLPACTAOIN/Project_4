from django.contrib.auth import get_user_model
from django.test import TestCase
from rest_framework.test import APIClient


class ObservationWorkflow(TestCase):
    def test_login_returns_account_and_expiring_token(self):
        user = get_user_model().objects.create_user("enumerator", password="field-test-pass")
        user.groups.add(self.author.groups.get(name="Field Enumerator"))
        response = APIClient().post("/api/v1/auth/login/", {"username": user.username, "password": "field-test-pass"})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["account_id"], user.pk)
        self.assertTrue(response.data["token"])
        self.assertTrue(response.data["expires_at"])


    def setUp(self):
        import tempfile
        from django.test import override_settings
        from .models import Farm
        self.media = tempfile.TemporaryDirectory()
        self.addCleanup(self.media.cleanup)
        self.settings_override = override_settings(MEDIA_ROOT=self.media.name)
        self.settings_override.enable()
        self.addCleanup(self.settings_override.disable)
        self.author = get_user_model().objects.create_user("collector", password="test-password")
        self.author.groups.create(name="Field Enumerator")
        self.admin = get_user_model().objects.create_superuser("reviewer", password="test-password")
        self.farm = Farm.objects.create(name="Sample Farm", enumerator=self.author)
        self.endpoint = f"/api/v1/farms/{self.farm.id}/field-observations/"
        self.api = APIClient()
        login = self.api.post("/api/v1/auth/login/", {"username":"collector","password":"test-password"})
        self.api.credentials(HTTP_AUTHORIZATION=f"Bearer {login.data['token']}")

    def test_farm_location_accuracy_is_optional_and_round_trips(self):
        import uuid

        for accuracy_fields, expected_status, expected_accuracy in (
            ({"location_accuracy": "45.2"}, 201, "45.2"),
            ({}, 201, None),
            ({"location_accuracy": None}, 201, None),
            ({"location_accuracy": "-0.1"}, 400, None),
        ):
            with self.subTest(accuracy_fields=accuracy_fields):
                farm_id = str(uuid.uuid4())
                result = self.api.post("/api/v1/farms/", {
                    "id": farm_id, "name": "North field", "area": "1.250",
                    "latitude": "14.000000", "longitude": "121.000000", **accuracy_fields,
                }, format="json")
                self.assertEqual(result.status_code, expected_status, result.data)
                if expected_status == 400:
                    self.assertIn("location_accuracy", result.data["fields"])
                    continue
                self.assertEqual(result.data["location_accuracy"], expected_accuracy)
                detail = f"/api/v1/farms/{farm_id}/"
                self.assertEqual(self.api.get(detail).data["location_accuracy"], expected_accuracy)
                edited = self.api.patch(detail, {"name": "Updated field"}, format="json")
                self.assertEqual(edited.status_code, 200, edited.data)
                self.assertEqual(edited.data["location_accuracy"], expected_accuracy)

    def test_photo_review_replay_correction_conflict_and_approval(self):
        import io
        import uuid
        from PIL import Image
        from django.core.files.uploadedfile import SimpleUploadedFile
        image = io.BytesIO()
        Image.new("RGB", (12, 12), "green").save(image, "JPEG")
        record_id = str(uuid.uuid4())
        payload = {"id":record_id, "change_id":str(uuid.uuid4()), "condition":"Healthy", "observed_on":"2026-11-27"}
        result = self.api.post(self.endpoint, dict(payload, photo=SimpleUploadedFile("field.jpg", image.getvalue(), content_type="image/jpeg")), format="multipart")
        self.assertEqual(result.status_code, 201, result.data)
        self.assertEqual(self.api.post(self.endpoint, payload).json(), result.json())
        self.assertEqual(self.api.get(self.endpoint).data["count"],1)
        detail = self.endpoint + record_id + "/"
        self.assertTrue(self.api.get(detail).data["has_photo"])
        phone_photo = self.api.get(detail + "photo/")
        self.assertEqual(phone_photo.status_code, 200)
        self.assertEqual(b"".join(phone_photo.streaming_content), image.getvalue())
        phone_photo.close()
        self.assertEqual(APIClient().get(detail + "photo/").status_code, 401)
        bare_id = str(uuid.uuid4())
        bare = {"id": bare_id, "change_id": str(uuid.uuid4()), "condition": "Dry", "observed_on": "2026-11-27"}
        self.assertEqual(self.api.post(self.endpoint, bare).status_code, 201)
        self.assertEqual(self.api.get(self.endpoint + bare_id + "/photo/").status_code, 404)
        edit = {"base_version":1, "change_id":str(uuid.uuid4()), "condition":"Recovering"}
        self.assertEqual(self.api.patch(detail,edit).status_code,403)
        self.client.force_login(self.admin)
        self.assertEqual(self.client.get(f"/admin/field/observation/{record_id}/change/").status_code, 404)
        self.assertContains(self.client.get("/review/"), f"/review/photos/{record_id}/")
        photo_response = self.client.get(f"/review/photos/{record_id}/")
        self.assertEqual(photo_response.status_code, 200)
        self.assertEqual(b"".join(photo_response.streaming_content), image.getvalue())
        photo_response.close()
        decision = {"id":record_id,"version":1,"decision":"needs_correction"}
        self.assertContains(self.client.post("/",decision),"Enter a correction note")
        self.assertEqual(self.client.post("/",dict(decision,note="Check leaf condition")).status_code,302)
        conflict = self.api.patch(detail,edit)
        self.assertEqual(conflict.status_code,409)
        self.assertEqual(conflict.data["current"]["correction_note"],"Check leaf condition")
        edited = self.api.patch(detail,dict(edit,base_version=2,change_id=str(uuid.uuid4())))
        self.assertEqual(edited.status_code,200,edited.data)
        self.assertEqual(self.api.get(detail).data["review_status"],"pending_review")
        self.assertTrue(self.api.get(detail).data["has_photo"])
        self.client.post("/",{"id":record_id,"version":3,"decision":"approved"})
        self.assertEqual(self.api.get(detail).data["review_status"],"approved")

    def test_rejects_invalid_photo_unassigned_farm_and_revoked_token(self):
        import uuid
        from django.core.files.uploadedfile import SimpleUploadedFile
        from .models import Farm
        payload = {"id":str(uuid.uuid4()),"change_id":str(uuid.uuid4()),"observed_on":"2026-11-27","condition":"Healthy","photo":SimpleUploadedFile("bad.jpg",b"bad")}
        response = self.api.post(self.endpoint,payload,format="multipart")
        self.assertEqual(response.status_code,400)
        self.assertIn("photo",response.data["fields"])
        self.assertEqual(self.api.get(self.endpoint).data["count"],0)
        other = Farm.objects.create(name="Other",enumerator=self.admin)
        self.assertEqual(self.api.get(f"/api/v1/farms/{other.id}/field-observations/").status_code,403)
        self.assertEqual(self.api.post("/api/v1/auth/logout/").status_code,204)
        self.assertEqual(self.api.get(self.endpoint).status_code,401)


    def test_farm_crop_permissions_and_validation(self):
        import uuid
        from django.contrib.auth.models import Group
        from .models import CropRecord
        farm_id = str(uuid.uuid4())
        farm = {"id": farm_id, "name": "North field", "area": "1.250", "latitude": "14.000000", "longitude": "121.000000"}
        self.assertEqual(self.api.post("/api/v1/farms/", farm).status_code, 201)
        self.assertEqual(self.api.post("/api/v1/farms/", farm).status_code, 200)
        self.assertEqual(self.api.get("/api/v1/farms/?search=North").data["count"], 1)
        endpoint = f"/api/v1/farms/{farm_id}/crops/"
        crop = {"id": str(uuid.uuid4()), "change_id": str(uuid.uuid4()), "crop_type": "Rice", "variety": "Red", "planting_date": "2026-01-10", "expected_harvest_date": "2026-01-09"}
        self.assertEqual(self.api.post(endpoint, crop).status_code, 400)
        crop["expected_harvest_date"] = "2026-05-10"
        self.assertEqual(self.api.post(endpoint, crop).status_code, 201)
        self.assertEqual(self.api.post(endpoint, crop).status_code, 200)
        edit = dict(crop, change_id=str(uuid.uuid4()), base_version=1, variety="Gold")
        self.assertEqual(self.api.patch(endpoint + crop["id"] + "/", edit).status_code, 200)
        self.assertEqual(self.api.patch(endpoint + crop["id"] + "/", edit).status_code, 200)
        stale = dict(edit, change_id=str(uuid.uuid4()), variety="Stale")
        self.assertEqual(self.api.patch(endpoint + crop["id"] + "/", stale).status_code, 409)
        observation = {"id": str(uuid.uuid4()), "change_id": str(uuid.uuid4()), "condition": "Healthy", "observed_on": "2026-01-10", "crop_record": crop["id"]}
        self.assertEqual(self.api.post(self.endpoint, observation).status_code, 400)
        self.assertEqual(self.api.post(f"/api/v1/farms/{farm_id}/field-observations/", observation).status_code, 201)
        self.assertEqual(self.api.delete(endpoint + crop["id"] + "/").status_code, 403)
        admin_api = APIClient()
        admin_login = admin_api.post("/api/v1/auth/login/", {"username": "reviewer", "password": "test-password"})
        admin_api.credentials(HTTP_AUTHORIZATION=f"Bearer {admin_login.data['token']}")
        self.assertEqual(admin_api.delete(endpoint + crop["id"] + "/").status_code, 409)
        self.assertEqual(admin_api.delete(f"/api/v1/farms/{farm_id}/").status_code, 409)
        operator = get_user_model().objects.create_user("operator", password="test-password")
        operator.groups.add(Group.objects.create(name="Farm Operator"))
        from .models import Farm
        Farm.objects.filter(pk=farm_id).update(operator=operator)
        other = APIClient()
        login = other.post("/api/v1/auth/login/", {"username": "operator", "password": "test-password"})
        other.credentials(HTTP_AUTHORIZATION=f"Bearer {login.data['token']}")
        self.assertEqual(other.get(endpoint).data["count"], 1)
        listed = other.get("/api/v1/farms/").data["results"][0]
        self.assertEqual((listed["operator_name"], listed["enumerator_name"]), ("operator", "collector"))
        self.assertEqual(self.api.get(f"/api/v1/farms/{farm_id}/").data["operator_name"], "operator")
        self.assertEqual(other.get(f"/api/v1/farms/{farm_id}/field-observations/").status_code, 200)
        self.assertEqual(other.post(endpoint, crop).status_code, 403)
        Farm.objects.filter(pk=farm_id).update(operator=None)
        self.assertEqual(other.get(endpoint).status_code, 403)
        self.assertIsNone(self.api.get(f"/api/v1/farms/{farm_id}/").data["operator_name"])
        self.assertTrue(CropRecord.objects.filter(pk=crop["id"]).exists())
