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
        edit = {"base_version":1, "change_id":str(uuid.uuid4()), "condition":"Recovering"}
        self.assertEqual(self.api.patch(detail,edit).status_code,403)
        self.client.force_login(self.admin)
        self.assertEqual(self.client.get(f"/review/photos/{record_id}/").status_code,200)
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

