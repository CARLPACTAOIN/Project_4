import json
import re
from datetime import date, timedelta
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group
from django.templatetags.static import static
from django.test import Client, SimpleTestCase, TestCase
from django.urls import reverse

from .models import CropRecord, Farm, FieldActivity, Observation
from .templatetags.farm_nav import initials
from .templatetags.farm_assets import farm_stylesheet


class WorkspaceStaticAssets(SimpleTestCase):
    def test_stylesheet_url_changes_when_the_file_changes(self):
        with TemporaryDirectory() as directory:
            stylesheet = Path(directory) / "theme.css"
            with patch("field.templatetags.farm_assets.finders.find", return_value=str(stylesheet)):
                stylesheet.write_text("body { color: green; }", encoding="utf-8")
                original = farm_stylesheet("field/theme.css")
                self.assertEqual(farm_stylesheet("field/theme.css"), original)

                stylesheet.write_text("body { color: indigo; }", encoding="utf-8")
                self.assertNotEqual(farm_stylesheet("field/theme.css"), original)

    def test_login_assets_and_admin_dependencies_are_served_with_debug_off(self):
        with self.settings(DEBUG=False):
            login = self.client.get(reverse("admin:login"))
            self.assertRegex(login.content.decode(), r'href="[^"]*workspace\.css\?v=[a-f0-9]{16}"')
            stylesheet = re.search(rb'href="([^"]*landing\.css\?v=[a-f0-9]{16})"', login.content)
            self.assertIsNotNone(stylesheet, "Sign-in must link to a versioned landing stylesheet")
            css = self.client.get(stylesheet[1].decode())
            self.assertEqual(css.status_code, 200)
            self.assertIn(b".landing-steps", b"".join(css.streaming_content))
            css.close()
            for asset, content_type in (
                ("field/workspace.css", "text/css"),
                ("field/admin.css", "text/css"),
                ("admin/css/base.css", "text/css"),
                ("admin/js/theme.js", "text/javascript"),
                ("field/landing.js", "text/javascript"),
                ("field/account_menu.js", "text/javascript"),
                ("field/fonts/instrument-sans.woff2", "font/woff2"),
                ("field/brand/linang-mark.svg", "image/svg+xml"),
                ("field/photos/nagacadan-terraces-1200.webp", "image/webp"),
                ("field/photos/nagacadan-terraces-2264.jpg", "image/jpeg"),
            ):
                with self.subTest(asset=asset):
                    response = self.client.get(static(asset))
                    self.assertEqual(response.status_code, 200)
                    self.assertTrue(response.headers["Content-Type"].startswith(content_type))
                    response.close()

    def test_unavailable_pages_use_the_workspace_theme(self):
        with self.settings(DEBUG=False):
            self.assertContains(self.client.get("/missing-page/"), static("field/workspace.css"),
                                status_code=404)
            csrf_client = Client(enforce_csrf_checks=True)
            self.assertContains(csrf_client.post(reverse("admin:login")), "Refresh the page and try again",
                                status_code=403)

    def test_admin_shell_preserves_the_shared_sticky_sidebar(self):
        stylesheet = Path(__file__).parent / "static" / "field" / "admin.css"
        css = stylesheet.read_text(encoding="utf-8")
        self.assertRegex(css, r"\.farm-admin:not\(\.popup\) #container\s*\{[^}]*height:\s*auto;")
        # The sidebar is styled once, in workspace.css; admin.css only places it in the grid.
        self.assertIn(".farm-admin:not(.popup) .sidebar { grid-column: 1; grid-row: 1 / 4; }", css)
        self.assertNotIn("#header.sidebar", css)
        shared = (stylesheet.parent / "workspace.css").read_text(encoding="utf-8")
        self.assertIn(".sidebar nav a[aria-current=page]", shared)


class AdaptiveLayout(TestCase):
    """Markup the small-screen layouts depend on."""

    def setUp(self):
        self.admin = get_user_model().objects.create_superuser("reviewer")
        self.client.force_login(self.admin)
        self.farm = Farm.objects.create(name="Riverbend <Farm>", enumerator=self.admin, area="2")
        self.records = [Observation.objects.create(id=uuid4(), farm=self.farm, author=self.admin, condition="Good",
                                                   observed_on=date(2026, 1, day)) for day in (1, 2, 3)]

    def test_every_signed_in_page_has_the_drawer_and_pending_badge(self):
        for url in (reverse("overview"), reverse("review"), reverse("reports"),
                    reverse("admin:field_farm_changelist"), reverse("admin:field_farm_add"),
                    reverse("admin:password_change"),
                    reverse("admin:auth_user_password_change", args=[self.admin.pk])):
            with self.subTest(url=url):
                page = self.client.get(url)
                self.assertContains(page, 'aria-controls="site-nav"', count=1)
                self.assertContains(page, 'id="site-nav"', count=1)
                self.assertContains(page, '<b>3<span class="visually-hidden"> waiting</span></b>', html=True)
        self.client.logout()
        self.assertNotContains(self.client.get(reverse("admin:login")), "site-nav")

    def test_account_menu_shows_identity_and_posts_sign_out(self):
        page = self.client.get(reverse("overview"))
        self.assertContains(page, 'popovertarget="account-menu"', count=1)
        self.assertContains(page, f"<strong>{self.admin.get_username()}</strong>", html=True)
        menu = page.content.decode().split('id="account-menu"', 1)[1].split("</form>", 1)[0]
        self.assertIn(f'method="post" action="{reverse("admin:logout")}"', menu)
        self.assertIn("csrfmiddlewaretoken", menu)

    def test_account_initials(self):
        for name, expected in (("review.demo", "RD"), ("Ana Maria Reyes", "AR"), ("linang", "L"),
                               ("ana.reyes@farm.example", "AR"), ("Ana O’Neil", "AO"), ("a_b", "AB"), ("@", "")):
            with self.subTest(name=name):
                self.assertEqual(initials(name), expected)

    def test_review_shows_one_observation_only_when_opened(self):
        listing = self.client.get(reverse("review"))
        self.assertFalse(listing.context["opened"])
        self.assertNotContains(listing, "review-steps")
        first, middle, last = self.records
        page = self.client.get(reverse("review"), {"open": middle.pk})
        self.assertTrue(page.context["opened"])
        self.assertContains(page, "2 of 3")
        self.assertEqual((page.context["previous_id"], page.context["next_id"]), (first.pk, last.pk))
        self.assertIsNone(self.client.get(reverse("review"), {"open": last.pk}).context["next_id"])
        self.assertFalse(self.client.get(reverse("review"), {"open": uuid4()}).context["opened"])
        failed = self.client.post(reverse("review"), {"id": middle.pk, "version": 1, "decision": "needs_correction", "note": ""})
        self.assertTrue(failed.context["opened"])
        self.assertContains(failed, "decision is-returning")

    def test_record_rows_carry_escaped_column_labels(self):
        page = self.client.get(reverse("admin:field_farm_changelist"), {"o": "1", "visit_due": "yes"})
        self.assertContains(page, 'data-label="GPS accuracy" role="cell"')
        self.assertContains(page, "Riverbend &lt;Farm&gt;")
        self.assertNotContains(page, "Riverbend <Farm>")
        self.assertContains(page, 'aria-sort="ascending"', count=1)
        self.assertContains(page, 'aria-label="Sort by"')
        self.assertContains(page, '<b>1<span class="visually-hidden"> active</span></b>', html=True)


class WorkspacePages(TestCase):
    @classmethod
    def setUpTestData(cls):
        cls.admin = get_user_model().objects.create_superuser("reviewer", password="workspace-pass")
        cls.farm = Farm.objects.create(name="South & East Farm", enumerator=cls.admin)

    def make_observation(self, **kwargs):
        return Observation.objects.create(
            id=uuid4(), farm=self.farm, author=self.admin, observed_on=date(2026, 11, 28),
            **kwargs,
        )

    def test_overview_embeds_only_located_farms_and_their_earliest_growing_crop(self):
        self.client.force_login(self.admin)
        located = Farm.objects.create(
            name="North </script> Farm", enumerator=self.admin, operator=self.admin,
            area="2.125", latitude=0, longitude=120, location_accuracy=30,
        )
        unknown = Farm.objects.create(name="Unknown accuracy", enumerator=self.admin, latitude=14, longitude=120)
        Farm.objects.create(name="Partial location", enumerator=self.admin, latitude=14)
        today = date(2026, 11, 29)
        for crop_type, days in (("Past crop", -1), ("Later crop", 31), ("Rice", 30)):
            CropRecord.objects.create(
                farm=located, crop_type=crop_type, planting_date=today - timedelta(days=60),
                expected_harvest_date=today + timedelta(days=days),
            )
        with patch("field.review.timezone.localdate", return_value=today):
            response = self.client.get(reverse("overview"))
        self.assertContains(response, "2 farms have no location yet")
        self.assertContains(response, "Map unavailable offline. 2 farms have locations.")
        self.assertContains(response, "https://unpkg.com/leaflet@1.9.4/dist/leaflet.js")
        self.assertContains(response, static("field/farm_map.js"))
        payload = re.search(r'<script id="farm-points" type="application/json">(.*?)</script>', response.content.decode())
        self.assertIsNotNone(payload)
        points = {point["id"]: point for point in json.loads(payload[1])}
        self.assertEqual(set(points), {str(located.pk), str(unknown.pk)})
        self.assertEqual(points[str(located.pk)], {
            "id": str(located.pk), "name": located.name, "lat": 0.0, "lng": 120.0,
            "accuracy": 30.0, "trusted": True, "operator": "reviewer", "area": "2.125",
            "crop": "Rice", "harvest_date": "2026-12-29", "harvest_soon": True,
            "admin_url": reverse("admin:field_farm_change", args=[located.pk]),
        })
        self.assertIsNone(points[str(unknown.pk)]["accuracy"])
        self.assertFalse(points[str(unknown.pk)]["trusted"])
        self.assertIsNone(points[str(unknown.pk)]["crop"])

    def test_overview_shows_the_empty_map_state_without_a_map_container(self):
        self.client.force_login(self.admin)
        response = self.client.get(reverse("overview"))
        self.assertContains(response, "No farm locations recorded yet. Capture a location from the mobile app when registering a farm.")
        self.assertContains(response, "1 farm has no location yet")
        self.assertNotContains(response, 'id="farm-map"')

    def test_landing_retains_django_sign_in_and_next(self):
        review_url = reverse("review")
        login_url = f"{reverse('admin:login')}?next={review_url}"
        landing = self.client.get(review_url, follow=True)
        self.assertContains(landing, "<title>Sign in · Linang</title>", html=True)
        self.assertContains(landing, 'aria-label="Linang"')
        self.assertContains(landing, static("field/brand/linang-mark.svg"))
        self.assertContains(landing, "Their accounts sign in on the app, not here.")
        self.assertContains(landing, "releases/latest/download/Linang.apk")
        self.assertContains(landing, 'autocomplete="current-password"')
        self.assertContains(landing, "https://creativecommons.org/licenses/by/2.0/")
        invalid = self.client.post(login_url, {"username": "reviewer", "password": "wrong", "next": review_url})
        self.assertContains(invalid, 'role="alert"')
        self.assertRedirects(self.client.post(login_url, {
            "username": "reviewer", "password": "workspace-pass", "next": review_url,
        }), review_url)
        self.assertRedirects(self.client.get(reverse("admin:index")), reverse("overview"))
        self.assertContains(self.client.get(reverse("overview")), "<h1>Overview</h1>", html=True)
        self.assertEqual(self.client.get(reverse("admin:logout")).status_code, 405)
        self.assertContains(self.client.get(reverse("overview")), 'id="sign-out-dialog"')
        self.assertContains(self.client.get(reverse("admin:field_farm_changelist")), 'id="sign-out-dialog"')
        self.assertRedirects(self.client.post(reverse("admin:logout")),
                             f"{reverse('admin:login')}?next={reverse('overview')}")
        self.assertEqual(self.client.get(review_url).status_code, 302)

    def test_review_search_counts_and_decision_keep_query(self):
        self.client.force_login(self.admin)
        Observation.objects.bulk_create([
            Observation(id=uuid4(), farm=self.farm, author=self.admin, observed_on=date(2026, 11, 28),
                        condition="Water stress") for _ in range(21)
        ])
        self.make_observation(condition="Healthy")
        self.make_observation(condition="Water stress", review_status=Observation.Status.APPROVED)
        url = f"{reverse('review')}?status=pending_review&q=Water&page=2"
        response = self.client.get(url)
        self.assertEqual(response.context["statuses"], [
            ("pending_review", "Pending Review", 21),
            ("needs_correction", "Needs Correction", 0),
            ("approved", "Approved", 1),
        ])
        self.assertNotContains(response, "Healthy")
        record, = response.context["records"].object_list
        result = self.client.post(url, {"id": record.id, "version": record.version, "decision": "approved"}, follow=True)
        following = Observation.objects.filter(review_status=Observation.Status.PENDING, condition="Water stress")             .order_by("observed_on", "id").first()
        self.assertEqual(result.redirect_chain[0][0],
                         f"{reverse('review')}?status=pending_review&q=Water&open={following.pk}")
        self.assertContains(result, "Observation approved.")
        self.assertEqual(result.context["records"].number, 1)
        self.assertEqual(result.context["selected"], following)
        record.refresh_from_db()
        self.assertEqual(record.review_status, Observation.Status.APPROVED)

    def test_review_opens_requested_observation_on_its_page(self):
        self.client.force_login(self.admin)
        records = [self.make_observation(condition=f"Check {n}") for n in range(22)]
        target = sorted(records, key=lambda r: (r.observed_on, r.id))[-1]
        response = self.client.get(f"{reverse('review')}?open={target.pk}")
        self.assertEqual(response.context["selected"], target)
        self.assertEqual(response.context["records"].number, 2)
        self.assertContains(response, 'aria-current="true"')
        self.assertContains(response, 'name="decision" value="needs_correction"')

    def test_correction_error_and_stale_version(self):
        self.client.force_login(self.admin)
        record = self.make_observation(condition="Water stress", version=2)
        path = reverse("review")
        blank = self.client.post(path, {"id": record.id, "version": 2, "decision": "needs_correction", "note": " "})
        self.assertContains(blank, "Enter a correction note for the enumerator.")
        stale = self.client.post(path, {"id": record.id, "version": 1, "decision": "approved"})
        self.assertContains(stale, "This observation has changed.")
        record.refresh_from_db()
        self.assertEqual(record.review_status, Observation.Status.PENDING)
        self.assertEqual(record.version, 2)

    def test_report_keeps_harvest_units_separate(self):
        self.client.force_login(self.admin)
        day = date(2026, 11, 28)
        crop = CropRecord.objects.create(farm=self.farm, crop_type="Rice", planting_date=day,
                                         expected_harvest_date=day)
        for quantity, unit in [(12, "kg"), (2, "sacks")]:
            FieldActivity.objects.create(
                id=uuid4(), farm=self.farm, author=self.admin, performed_on=day,
                activity_type=FieldActivity.Type.HARVEST, crop_record=crop, quantity=quantity, unit=unit,
            )
        response = self.client.get(reverse("reports"))
        self.assertContains(response, "12 kg")
        self.assertContains(response, "2 sacks")
        harvest_admin = reverse("admin:field_fieldactivity_changelist") + "?activity_type__exact=harvest"
        self.assertEqual(self.client.get(harvest_admin).context["cl"].result_count, 2)

    def test_overview_surfaces_overdue_harvests_and_unassigned_farms(self):
        self.client.force_login(self.admin)
        from django.utils import timezone
        from datetime import timedelta
        today = timezone.localdate()
        late = CropRecord.objects.create(farm=self.farm, crop_type="Corn", variety="Sweet",
                                         planting_date=today - timedelta(days=100),
                                         expected_harvest_date=today - timedelta(days=5))
        harvested = CropRecord.objects.create(farm=self.farm, crop_type="Onion", variety="Red",
                                              planting_date=today - timedelta(days=100),
                                              expected_harvest_date=today - timedelta(days=3))
        FieldActivity.objects.create(id=uuid4(), farm=self.farm, author=self.admin, performed_on=today,
                                     activity_type=FieldActivity.Type.HARVEST, crop_record=harvested,
                                     quantity=4, unit="kg")
        CropRecord.objects.create(farm=self.farm, crop_type="Rice", variety="NSIC Rc 160",
                                  planting_date=today, expected_harvest_date=today + timedelta(days=10))
        self.make_observation(condition="Yellowing")
        response = self.client.get(reverse("overview"))
        self.assertEqual(response.context["pending_count"], 1)
        self.assertEqual(response.context["due_soon_count"], 1)
        self.assertEqual([crop.pk for crop in response.context["overdue_harvests"]], [late.pk])
        self.assertContains(response, "5 days late")
        self.assertContains(response, "In 10 days")
        self.assertContains(response, "No farm operator assigned")
        self.assertContains(response, f"?open={Observation.objects.get().pk}")

    def test_report_charts_use_recorded_values_only(self):
        self.client.force_login(self.admin)
        from django.utils import timezone
        today = timezone.localdate()
        CropRecord.objects.create(farm=self.farm, crop_type="Rice", planting_date=today,
                                  expected_harvest_date=today)
        self.make_observation(condition="Fine", review_status=Observation.Status.APPROVED)
        response = self.client.get(reverse("reports"))
        self.assertEqual([month["total"] for month in response.context["calendar"]], [1, 0, 0, 0, 0, 0])
        self.assertEqual({row["status"]: row["total"] for row in response.context["review_split"]},
                         {"pending_review": 0, "needs_correction": 0, "approved": 1})
        self.assertEqual(response.context["harvest_charts"], [])
        self.assertContains(response, "No harvests recorded")
        self.assertContains(response, "registered farm")

    def test_admin_theme_wraps_record_forms_and_account_pages(self):
        self.client.force_login(self.admin)
        paths = [
            reverse("admin:field_farm_changelist"),
            reverse("admin:field_farm_add"),
            reverse("admin:field_farm_change", args=[self.farm.pk]),
            reverse("admin:field_farm_delete", args=[self.farm.pk]),
            reverse("admin:password_change"),
            reverse("admin:password_change_done"),
        ]
        for path in paths:
            with self.subTest(path=path):
                page = self.client.get(path)
                self.assertRegex(page.content.decode(), r'href="[^"]*admin\.css\?v=[a-f0-9]{16}"')
                self.assertContains(page, "farm-admin")
                self.assertContains(page, 'class="sidebar"')
                self.assertContains(page, 'class="sidebar-brand"')
                self.assertContains(page, 'aria-current="page"')
                self.assertNotContains(page, 'class="admin-workspace-nav"')
                self.assertNotContains(page, 'id="nav-sidebar"')

    def test_admin_pages_use_the_farm_shell_without_django_base_styles(self):
        self.client.force_login(self.admin)
        markup = self.client.get(reverse("admin:field_farm_changelist")).content.decode()

        self.assertIn('class="farm-ui farm-admin', markup)
        self.assertNotIn("admin/css/base.css", markup)
        self.assertNotIn("admin/css/responsive.css", markup)
        self.assertNotIn("admin/css/dark_mode.css", markup)
        self.assertNotIn("admin/css/nav_sidebar.css", markup)
        self.assertEqual(markup.count("field/workspace.css"), 1)
        self.assertEqual(markup.count("field/admin.css"), 1)
        self.assertLess(markup.index("admin/css/changelists.css"), markup.index("field/admin.css"))

    def test_record_screens_drop_generic_admin_machinery(self):
        self.client.force_login(self.admin)
        record = self.make_observation(condition="Healthy")
        self.assertRedirects(self.client.get(reverse("admin:index")), reverse("overview"))
        self.assertRedirects(self.client.get("/admin/field/"), reverse("admin:field_farm_changelist"))
        # Roles are fixed groups and observations go through the review queue.
        self.assertEqual(self.client.get("/admin/auth/group/").status_code, 404)
        self.assertEqual(self.client.get(f"/admin/field/observation/{record.pk}/change/").status_code, 404)

        listing = self.client.get(reverse("admin:field_farm_changelist"))
        self.assertContains(listing, "<h1>Farms</h1>", html=True)
        self.assertContains(listing, "Add farm")
        self.assertContains(listing, 'aria-current="page"><svg', count=1)
        for removed in ("action-checkbox", 'id="changelist-filter"', "Delete selected"):
            self.assertNotContains(listing, removed)
        activities = self.client.get(reverse("admin:field_fieldactivity_changelist"))
        self.assertContains(activities, 'aria-label="Filter by activity type"')
        self.assertNotContains(activities, "Add field activity")
        self.assertContains(activities, "No field activities yet")

        form = self.client.get(reverse("admin:field_farm_change", args=[self.farm.pk]))
        self.assertContains(form, "Crops on this farm")
        self.assertContains(form, f"?farm={self.farm.pk}")
        for removed in ("historylink", "_continue", "_addanother", "Name:"):
            self.assertNotContains(form, removed)
        self.assertContains(self.client.get(reverse("admin:field_farm_add")), "_addanother")


class RecordRules(TestCase):
    @classmethod
    def setUpTestData(cls):
        users = get_user_model().objects
        cls.admin = users.create_superuser("reviewer", password="workspace-pass")
        cls.enumerator = users.create_user("collector")
        cls.operator = users.create_user("grower")
        cls.enumerator.groups.add(Group.objects.create(name="Field Enumerator"))
        cls.operator.groups.add(Group.objects.create(name="Farm Operator"))
        cls.farm = Farm.objects.create(name="North", enumerator=cls.enumerator)

    def setUp(self):
        self.client.force_login(self.admin)

    def test_farm_people_choices_follow_roles(self):
        form = self.client.get(reverse("admin:field_farm_add")).context["adminform"].form
        self.assertEqual(list(form.fields["enumerator"].queryset), [self.enumerator])
        self.assertEqual(list(form.fields["operator"].queryset), [self.operator])

    def test_crop_edit_bumps_version_for_sync_conflicts(self):
        crop = CropRecord.objects.create(farm=self.farm, crop_type="Rice", variety="Red",
                                         planting_date=date(2026, 3, 1), expected_harvest_date=date(2026, 7, 1))
        response = self.client.post(reverse("admin:field_croprecord_change", args=[crop.pk]), {
            "crop_type": "Rice", "variety": "Gold", "planting_date": "2026-03-01", "expected_harvest_date": "2026-07-01",
        })
        self.assertEqual(response.status_code, 302)
        crop.refresh_from_db()
        self.assertEqual((crop.variety, crop.version), ("Gold", 2))

    def test_record_screen_summarises_the_record_and_keeps_delete_apart(self):
        crop = CropRecord.objects.create(farm=self.farm, crop_type="Rice", variety="Red",
                                         planting_date=date(2020, 3, 1), expected_harvest_date=date(2020, 7, 1))
        page = self.client.get(reverse("admin:field_croprecord_change", args=[crop.pk]))
        self.assertContains(page, 'class="record-facts"')
        self.assertContains(page, "Harvest overdue")
        self.assertContains(page, reverse("admin:field_farm_change", args=[self.farm.pk]))
        self.assertContains(page, "Activity on this crop")
        self.assertContains(page, 'type="date"')
        self.assertNotContains(page, 'name="farm"')  # Fixed once saved; shown in the summary instead.
        self.assertContains(page, "Save changes")
        self.assertContains(page, 'class="record-danger"')
        self.assertNotContains(page, "deletelink")
        farm = self.client.get(reverse("admin:field_farm_change", args=[self.farm.pk]))
        self.assertContains(farm, "Not captured")
        self.assertNotContains(farm, 'id="farm-map"')
        self.assertContains(self.client.get(reverse("admin:field_farm_add")), ">Add farm</button>")

    def test_account_role_is_a_single_choice(self):
        url = reverse("admin:auth_user_change", args=[self.enumerator.pk])
        self.assertEqual(self.client.get(url).context["adminform"].form.initial["role"], "Field Enumerator")
        response = self.client.post(url, {"username": "collector", "first_name": "", "last_name": "",
                                          "role": "Farm Operator", "is_active": "on"})
        self.assertEqual(response.status_code, 302)
        self.enumerator.refresh_from_db()
        self.assertEqual(list(self.enumerator.groups.values_list("name", flat=True)), ["Farm Operator"])
        self.assertFalse(self.enumerator.is_staff)

        added = self.client.post(reverse("admin:auth_user_add"), {
            "username": "lead", "role": "Administrator", "password1": "a-Long-pass-123", "password2": "a-Long-pass-123",
        })
        self.assertEqual(added.status_code, 302)
        lead = get_user_model().objects.get(username="lead")
        self.assertTrue(lead.is_superuser and lead.is_staff)
        self.assertFalse(lead.groups.exists())

    def test_administrators_cannot_lock_themselves_out(self):
        url = reverse("admin:auth_user_change", args=[self.admin.pk])
        response = self.client.post(url, {"username": "reviewer", "role": "Field Enumerator"})
        errors = response.context["adminform"].form.errors
        self.assertEqual(errors["role"], ["You can't remove your own administrator role."])
        self.assertEqual(errors["is_active"], ["You can't turn off your own sign-in."])
        self.admin.refresh_from_db()
        self.assertTrue(self.admin.is_superuser and self.admin.is_active)
