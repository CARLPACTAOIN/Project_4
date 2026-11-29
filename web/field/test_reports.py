import csv
from codecs import BOM_UTF8
from datetime import date, timedelta
from decimal import Decimal
from io import StringIO
from unittest.mock import patch
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.test import TestCase
from django.urls import reverse

from .models import CropRecord, Farm, FieldActivity, Observation


class ReportsTests(TestCase):
    today = date(2026, 11, 29)

    @classmethod
    def setUpTestData(cls):
        cls.admin = get_user_model().objects.create_superuser("administrator")

    def setUp(self):
        self.client.force_login(self.admin)
        clock = patch("field.reports.timezone.localdate", return_value=self.today)
        clock.start()
        self.addCleanup(clock.stop)

    def farm(self, name, **fields):
        return Farm.objects.create(name=name, enumerator=self.admin, **fields)

    def crop(self, farm, crop_type="Rice", due=0):
        return CropRecord.objects.create(
            farm=farm, crop_type=crop_type, variety="Local",
            planting_date=self.today - timedelta(days=100),
            expected_harvest_date=self.today + timedelta(days=due),
        )

    def harvest(self, crop, quantity, unit="kg", days_ago=0):
        return FieldActivity.objects.create(
            id=uuid4(), farm=crop.farm, author=self.admin, crop_record=crop,
            activity_type=FieldActivity.Type.HARVEST, quantity=quantity, unit=unit,
            performed_on=self.today - timedelta(days=days_ago),
        )

    def observe(self, farm, days_ago, status=Observation.Status.PENDING, crop=None):
        return Observation.objects.create(
            id=uuid4(), farm=farm, author=self.admin, crop_record=crop, condition="Healthy",
            observed_on=self.today - timedelta(days=days_ago), review_status=status,
        )

    def report(self):
        response = self.client.get(reverse("reports"))
        self.assertEqual(response.status_code, 200)
        return response

    def actions(self):
        return {group["title"]: group for group in self.report().context["action_groups"]}

    def test_csv_requires_superuser_access_like_the_report(self):
        user_model = get_user_model()
        non_staff = user_model.objects.create_user("operator")
        staff = user_model.objects.create_user("staff", is_staff=True)
        for user, status in ((None, 302), (non_staff, 302), (staff, 403)):
            with self.subTest(user=user):
                self.client.logout()
                if user:
                    self.client.force_login(user)
                for page in ("reports", "reports-csv"):
                    url = reverse(page)
                    response = self.client.get(url)
                    self.assertEqual(response.status_code, status)
                    if status == 302:
                        self.assertRedirects(response, f"{reverse('admin:login')}?next={url}")

    def test_csv_exports_the_by_farm_rows_with_gps_and_excel_encoding(self):
        farm = self.farm("Ñarra", operator=self.admin, area=2, latitude=-14, longitude=120, location_accuracy=30)
        crop = self.crop(farm)
        self.harvest(crop, 2500, days_ago=1)
        self.harvest(crop, 12, "sacks")
        self.farm("Alpha", latitude=14, location_accuracy=15)

        report = self.report()
        url = reverse("reports-csv")
        self.assertContains(report, f'href="{url}"')
        self.assertContains(report, "data-print")
        self.assertNotContains(report, "unpkg.com/leaflet")
        response = self.client.get(url)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response["Content-Type"], "text/csv; charset=utf-8")
        self.assertEqual(response["Content-Disposition"], 'attachment; filename="linang-farms-2026-11-29.csv"')
        self.assertTrue(response.content.startswith(BOM_UTF8))
        header, *rows = csv.reader(StringIO(response.content.decode("utf-8-sig")))
        self.assertEqual(header, [
            "Farm", "Operator", "Area (ha)", "Latitude", "Longitude", "GPS accuracy (m)",
            "Trusted location", "Yield (kg/ha)", "Harvested (kg)", "Harvested (sacks)",
            "Growing", "Field work", "Last activity",
        ])
        self.assertEqual([row[0] for row in rows], [row.name for row in report.context["farms"]])
        self.assertEqual(rows[0], ["Alpha", "", "", "14.000000", "", "15.0", "No", "", "", "", "0", "0", ""])
        self.assertEqual(rows[1], [
            "Ñarra", "administrator", "2.000", "-14.000000", "120.000000", "30.0", "Yes",
            "1250", "2500", "12", "1", "2", "2026-11-29",
        ])

    def test_csv_escapes_formula_prefixes_in_farm_and_operator_names(self):
        operator = get_user_model().objects.create_user("operator", first_name="=Operator")
        names = [prefix + "Farm" for prefix in ("=", "+", "-", "@", "\t", "\r")]
        for name in names:
            self.farm(name, operator=operator)
        response = self.client.get(reverse("reports-csv"))
        rows = csv.DictReader(StringIO(response.content.decode("utf-8-sig"), newline=""))
        self.assertCountEqual([(row["Farm"], row["Operator"]) for row in rows],
                              [("'" + name, "'=Operator") for name in names])

    def test_yield_sums_kg_per_cycle_and_excludes_sacks_and_missing_or_zero_areas(self):
        farm = self.farm("Measured farm", area=2)
        old = self.crop(farm)
        self.harvest(old, 100, days_ago=10)
        current = self.crop(farm)
        self.harvest(current, 150)
        self.harvest(current, 250)
        self.harvest(current, 12, "sacks")
        self.harvest(self.crop(self.farm("Sacks only", area=2)), 6, "sacks")
        for area in (None, 0):
            self.harvest(self.crop(self.farm(f"Area {area}", area=area)), 1000)

        response = self.report()
        rice, = response.context["crop_yields"]
        self.assertEqual(
            (rice["harvested_count"], rice["count"], rice["average"], rice["minimum"], rice["maximum"]),
            (5, 2, Decimal("125"), Decimal("50"), Decimal("200")),
        )
        farm_rows = {row.name: row for row in response.context["farms"]}
        self.assertEqual(farm_rows[farm.name].yield_kg_ha, Decimal("200"))
        self.assertEqual(farm_rows[farm.name].harvest_sacks, Decimal("12"))
        for name in ("Sacks only", "Area None", "Area 0"):
            self.assertIsNone(farm_rows[name].yield_kg_ha)
        self.assertContains(response, "125 kg/ha average")
        self.assertContains(response, "Yield assumes the crop covers the whole farm area.")

    def test_latest_sack_only_cycle_has_no_kg_yield(self):
        farm = self.farm("Mixed units over time", area=2)
        self.harvest(self.crop(farm), 100, days_ago=1)
        self.harvest(self.crop(farm), 4, "sacks")
        self.assertIsNone(self.report().context["farms"][0].yield_kg_ha)

    def test_low_yield_is_inclusive_at_75_percent_and_requires_two_measured_cycles(self):
        low = self.farm("Boundary farm", area=2)
        high = self.farm("Higher-yield farm", area=4)
        self.harvest(self.crop(low), 150)
        self.harvest(self.crop(high), 500)
        self.harvest(self.crop(low, "Corn"), 20)
        self.harvest(self.crop(high, "Corn"), 100, "sacks")
        self.harvest(self.crop(low, "Beans"), 152)
        self.harvest(self.crop(high, "Beans"), 496)
        repeating = self.farm("Farm with repeating yield", area=6)
        repeating_low = self.crop(repeating, "Wheat")
        self.harvest(repeating_low, 3)
        self.harvest(self.crop(repeating, "Wheat"), 5)

        response = self.report()
        self.assertEqual(
            [(row["farm_id"], row["crop_type"], row["rate"], row["below_average"])
             for row in response.context["low_yields"]],
            [(low.pk, "Rice", Decimal("75"), Decimal("25")),
             (repeating.pk, "Wheat", Decimal("0.5"), Decimal("25"))],
        )
        self.assertContains(response, reverse("admin:field_farm_change", args=[low.pk]))

    def test_outlook_window_includes_today_and_day_30_and_sorts_by_date(self):
        farm = self.farm("Upcoming farm", area=Decimal("2.5"), operator=self.admin)
        at_30 = self.crop(farm, due=30)
        self.crop(farm, due=31)
        at_0 = self.crop(farm, due=0)
        self.crop(farm, due=-1)

        response = self.report()
        self.assertEqual([(crop.pk, crop.days_away) for crop in response.context["outlook"]],
                         [(at_0.pk, 0), (at_30.pk, 30)])
        self.assertEqual(response.context["outlook_area"], Decimal("5"))
        self.assertContains(response, "5 ha in all")

    def test_overdue_requires_past_date_and_no_linked_harvest(self):
        farm = self.farm("Harvest follow-up")
        due = self.crop(farm, due=-1)
        recorded = self.crop(farm, due=-3)
        self.harvest(recorded, 5, "sacks")
        self.crop(farm, due=0)
        group = self.actions()["Overdue harvests"]
        self.assertEqual(group["count"], 1)
        self.assertEqual(group["rows"], [due])

    def test_visit_uses_observation_date_including_the_14_day_boundary(self):
        recent = self.farm("Recent")
        boundary = self.farm("Boundary")
        old = self.farm("Old")
        never = self.farm("Never")
        self.observe(recent, 13)
        self.observe(boundary, 14)
        self.observe(old, 15)
        group = self.actions()["Not visited"]
        self.assertEqual(group["count"], 2)
        self.assertEqual(group["rows"], [never, old])

    def test_review_wait_is_strictly_older_than_seven_days_and_pending(self):
        farm = self.farm("Review farm")
        self.observe(farm, 7)
        old = self.observe(farm, 8)
        correction = self.observe(farm, 9, Observation.Status.CORRECTION)
        self.observe(farm, 10, Observation.Status.APPROVED)
        groups = self.actions()
        self.assertEqual(groups["Waiting for review"]["rows"], [old])
        self.assertEqual(groups["Corrections outstanding"]["rows"], [correction])
        filtered = self.client.get(groups["Waiting for review"]["url"])
        self.assertEqual(filtered.status_code, 200)
        self.assertEqual(list(filtered.context["records"]), [old])

    def test_data_quality_counts_missing_and_inaccurate_data(self):
        trusted = self.farm("Trusted", latitude=0, longitude=120, location_accuracy=30,
                            area=1, operator=self.admin)
        inaccurate = self.farm("Low accuracy", latitude=14, longitude=120, location_accuracy="30.1", area=0)
        unknown = self.farm("Unknown accuracy", latitude=14, longitude=120, area=3)
        self.farm("Partial coordinates", latitude=14, location_accuracy=15)
        self.farm("No coordinates")
        self.observe(trusted, 0, crop=self.crop(trusted))
        self.crop(inaccurate)
        self.crop(unknown)
        self.observe(unknown, 0)  # A farm observation without a crop link does not count for that crop.

        response = self.report()
        self.assertEqual(response.context["quality"], {
            "no_coordinates": 2, "low_accuracy": 1, "trustworthy": 1,
            "no_area": 3, "no_operator": 4, "no_observations": 2,
        })
        self.assertContains(response, '1<small> of 5 farms</small>', html=False)

    def test_action_lists_are_capped_and_overflow_links_filter_records(self):
        for index in range(11):
            self.crop(self.farm(f"Farm {index:02}"), due=-1)
        recent = self.farm("Recently observed")
        self.observe(recent, 0)
        self.crop(recent, due=-1)
        with_harvest = self.crop(recent, due=-1)
        self.harvest(with_harvest, 1, "sacks")

        groups = self.actions()
        for title, expected in (("Not visited", 11), ("Overdue harvests", 12)):
            with self.subTest(title=title):
                group = groups[title]
                self.assertEqual((len(group["rows"]), group["count"], group["more"]),
                                 (10, expected, expected - 10))
                response = self.client.get(group["url"])
                self.assertEqual(response.status_code, 200)
                self.assertEqual(response.context["cl"].result_count, expected)

    def test_empty_database_renders_sections_in_decision_order(self):
        response = self.report()
        self.assertEqual(response.context["farm_count"], 0)
        self.assertContains(response, "No farms registered yet.")
        self.assertContains(response, "No harvests recorded")
        html = response.content.decode()
        section_ids = ("yield", "outlook", "action", "quality", "plantings", "activity", "review", "farms")
        positions = [html.index(f'id="{section}-title"') for section in section_ids]
        self.assertEqual(positions, sorted(positions))
