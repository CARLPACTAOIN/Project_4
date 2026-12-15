import re
from datetime import date
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group
from django.db import IntegrityError, transaction
from django.test import TestCase
from django.urls import get_resolver
from rest_framework.test import APIClient

from .models import CropRecord, Farm, FieldActivity, Observation
from .openapi import document


class ContractTests(TestCase):
    def setUp(self):
        self.user = get_user_model().objects.create_user("collector", password="field-test-pass")
        self.user.groups.add(Group.objects.get_or_create(name="Field Enumerator")[0])
        self.farm = Farm.objects.create(name="Sample", enumerator=self.user)
        self.root = f"/api/v1/farms/{self.farm.pk}/"
        self.api = APIClient()
        login = self.api.post("/api/v1/auth/login/", {"username": "collector", "password": "field-test-pass"})
        self.api.credentials(HTTP_AUTHORIZATION=f"Bearer {login.data['token']}")

    def crop(self, kind="Rice"):
        return CropRecord.objects.create(farm=self.farm, crop_type=kind, variety="Local",
                                         planting_date="2026-01-01", expected_harvest_date="2026-05-01")

    def test_schema_lists_every_route_and_method(self):
        expected = {}
        for route in get_resolver().url_patterns:
            path = "/" + re.sub(r"<uuid:(\w+)>", r"{\1}", str(route.pattern))
            if not path.startswith("/api/v1/"):
                continue
            methods = {m for m in ("get", "post", "patch", "delete") if hasattr(route.callback.view_class, m)}
            # Views shared by a list and a record URL answer 405 for the methods that do not fit.
            if path.endswith("{record_id}/") or path.endswith("{farm_id}/"):
                methods -= {"post"}
            else:
                methods -= {"patch", "delete"}
            expected[path] = methods
        actual = {path: set(methods) - {"parameters"} for path, methods in document()["paths"].items()}
        self.assertEqual(actual, expected)

    def test_every_reference_resolves(self):
        schemas = document()["components"]["schemas"]
        for name in re.findall(r"#/components/schemas/(\w+)", str(document())):
            self.assertIn(name, schemas)

    def test_swagger_page_and_its_files_are_served(self):
        self.assertEqual(self.client.get("/api/openapi.json").json()["openapi"], "3.0.3")
        page = self.client.get("/api/docs/").content.decode()
        files = re.findall(r'(?:src|href)="([^"]+)"', page)
        self.assertEqual(len(files), 2)
        for url in files:
            self.assertEqual(self.client.get(url).status_code, 200, url)

    def test_framework_errors_use_the_api_format(self):
        requests = [
            (404, "record_not_found", self.api.get("/api/v1/farms/?page=99")),
            (405, "method_not_allowed", self.api.put("/api/v1/farms/", {}, format="json")),
            (400, "validation_error", self.api.post("/api/v1/farms/", "{", content_type="application/json")),
            (415, "unsupported_media_type", self.api.post("/api/v1/farms/", "x", content_type="text/csv")),
            (401, "session_invalid", APIClient().get("/api/v1/farms/")),
        ]
        for status, code, response in requests:
            with self.subTest(code=code):
                self.assertEqual(response.status_code, status)
                self.assertEqual(response.data["code"], code)
                self.assertTrue(response.data["message"])

    def test_malformed_sign_in_and_writes_are_rejected(self):
        for data in ([], "text", {}, {"username": ["a"], "password": {}}, {"username": "a\x00", "password": "b"}):
            with self.subTest(data=data):
                self.assertEqual(APIClient().post("/api/v1/auth/login/", data, format="json").status_code, 401)
        for path in ("/api/v1/farms/", self.root + "crops/", self.root + "field-observations/"):
            for data in ([], "text"):
                with self.subTest(path=path, data=data):
                    self.assertEqual(self.api.post(path, data, format="json").status_code, 400)

    def test_methods_that_do_not_fit_the_url_return_405(self):
        for method, path in [("patch", "/api/v1/farms/"), ("delete", "/api/v1/farms/"), ("post", self.root),
                             ("patch", self.root + "crops/"), ("delete", self.root + "crops/"),
                             ("post", f"{self.root}crops/{self.crop().pk}/")]:
            with self.subTest(method=method, path=path):
                self.assertEqual(getattr(self.api, method)(path, {}, format="json").status_code, 405)

    def test_lists_can_be_filtered(self):
        for kind in ("Rice", "Corn"):
            self.crop(kind)
        for status in Observation.Status.values:
            Observation.objects.create(id=uuid4(), farm=self.farm, author=self.user, observed_on=date(2026, 2, 1),
                                       condition="Healthy", review_status=status)
        for kind in ("planting", "irrigation"):
            FieldActivity.objects.create(id=uuid4(), farm=self.farm, author=self.user, activity_type=kind,
                                         performed_on=date(2026, 2, 1))
        for path, count in [("crops/", 2), ("crops/?search=ric", 1), ("field-observations/", 3),
                            ("field-observations/?status=approved", 1), ("field-observations/?search=zzz", 0),
                            ("field-activities/?type=planting", 1), ("crops/?search=%00", 2)]:
            with self.subTest(path=path):
                self.assertEqual(self.api.get(self.root + path).data["count"], count)

    def test_database_rejects_invalid_records(self):
        for fields in ({"area": 0}, {"latitude": 91}, {"longitude": -181}, {"location_accuracy": -1}):
            with self.subTest(fields=fields), self.assertRaises(IntegrityError), transaction.atomic():
                Farm.objects.create(name="Bad", enumerator=self.user, **fields)
        with self.assertRaises(IntegrityError), transaction.atomic():
            CropRecord.objects.create(farm=self.farm, crop_type="Rice", variety="Local",
                                      planting_date=date(2026, 2, 1), expected_harvest_date=date(2026, 1, 1))
        with self.assertRaises(IntegrityError), transaction.atomic():
            Observation.objects.create(id=uuid4(), farm=self.farm, author=self.user, observed_on=date(2026, 1, 1),
                                       condition="x", review_status="unknown")
