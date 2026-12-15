"""Populate one explicitly named database with a large, fictional demonstration dataset.

Existing records are never changed or deleted. Dates are relative to the day it runs.
"""
import os
import random
from datetime import timedelta
from decimal import Decimal
from io import BytesIO
from uuid import NAMESPACE_URL, uuid5

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError
from django.core.files.base import ContentFile
from django.core.files.storage import default_storage
from django.core.management.base import BaseCommand, CommandError
from django.db import connection, transaction
from django.utils import timezone
from PIL import Image, ImageDraw

from field.models import (
    ActivityReceipt, CropReceipt, CropRecord, Farm, FieldActivity, Observation, Receipt,
)

ENUMERATORS = ["Ana Reyes", "Marco Santos", "Liza Mendoza", "Paolo Garcia", "Grace Villanueva", "Noel Aquino"]
OPERATORS = [
    "Ramon Cruz", "Teresa Bautista", "Eduardo Ramos", "Luz Fernandez", "Danilo Torres",
    "Rosario Castillo", "Arturo Navarro", "Gloria Salazar", "Benigno Flores", "Marites Domingo",
    "Rodel Pascual", "Corazon Valdez", "Ernesto Aguilar", "Imelda Soriano", "Jaime Mercado",
]
FARM_FIRST = ["Maligaya", "San Isidro", "Bagong Silang", "Mabini", "Luntian", "Masagana", "Santa Rita",
              "Talavera", "Bukang Liwayway", "Pag-asa", "Sampaguita", "Narra"]
FARM_SECOND = ["Farm", "Fields", "Homestead", "Family Farm"]
# Inland farming towns, as (latitude, longitude) of the town area. About 70% of farms are
# in Mindanao, mostly SOCCSKSARGEN (Region 12); the rest are spread over other farm provinces.
MINDANAO_TOWNS = [
    (6.502, 124.847),  # Koronadal, South Cotabato
    (6.330, 124.950),  # Tupi, South Cotabato
    (6.620, 124.750),  # Tantangan, South Cotabato
    (6.420, 124.780),  # Banga, South Cotabato
    (6.370, 124.745),  # Surallah, South Cotabato
    (6.520, 124.660),  # Norala, South Cotabato
    (6.220, 125.060),  # Polomolok, South Cotabato
    (6.630, 124.605),  # Isulan, Sultan Kudarat
    (6.690, 124.680),  # Tacurong, Sultan Kudarat
    (6.720, 124.520),  # Esperanza, Sultan Kudarat
    (7.190, 124.530),  # Midsayap, Cotabato
    (7.110, 124.820),  # Kabacan, Cotabato
    (6.950, 124.880),  # M'lang, Cotabato
    (7.010, 125.090),  # Kidapawan, Cotabato
    (7.280, 124.420),  # Pigcawayan, Cotabato
    (6.260, 125.280),  # Malungon, Sarangani
    (7.906, 125.094),  # Valencia, Bukidnon
    (6.750, 125.300),  # Digos (inland), Davao del Sur
]
OTHER_TOWNS = [
    (15.716, 120.904),  # Science City of Munoz, Nueva Ecija
    (17.148, 121.889),  # Ilagan, Isabela
    (15.980, 120.570),  # Urdaneta, Pangasinan
    (15.480, 120.600),  # Tarlac City, Tarlac
    (13.580, 123.300),  # Pili, Camarines Sur
    (10.940, 122.630),  # Pototan, Iloilo
    (10.420, 122.930),  # La Carlota, Negros Occidental
    (9.820, 124.200),   # Carmen, Bohol
    (11.190, 124.570),  # Kananga, Leyte
]


def demo_location(i):
    """Farm i's location: 34 of the 48 farms in Mindanao, jittered up to about 2.5 km from a town."""
    rng = random.Random(f"farm-location-{i}")
    towns = MINDANAO_TOWNS if (i * 7) % 48 < 34 else OTHER_TOWNS
    lat, lon = towns[rng.randrange(len(towns))]
    return (Decimal(round(lat * 1e6) + rng.randrange(-22000, 22000)).scaleb(-6),
            Decimal(round(lon * 1e6) + rng.randrange(-22000, 22000)).scaleb(-6))
# crop: (varieties, days to harvest, (min, max) kg per hectare, can be recorded in sacks)
CROPS = {
    "Rice": (["NSIC Rc222", "NSIC Rc216", "NSIC Rc160"], 112, (3800, 5600), True),
    "Corn": (["Pioneer P3396", "NK6410", "IPB Var 6"], 105, (4200, 6500), True),
    "Onion": (["Red Creole", "Super Pinoy"], 100, (9000, 14000), False),
    "Tomato": (["Diamante Max", "Apollo"], 80, (14000, 22000), False),
    "Eggplant": (["Casino", "Calixto"], 90, (12000, 19000), False),
    "Mung bean": (["Pag-asa 7", "Pag-asa 19"], 65, (700, 1200), True),
}
ROTATIONS = [("Rice", "Rice", "Mung bean"), ("Rice", "Corn"), ("Rice", "Onion"),
             ("Corn", "Mung bean", "Rice"), ("Tomato", "Eggplant"), ("Rice", "Tomato")]
HEALTHY = [("Healthy", "", "Uniform stand and good color across the plot."),
           ("Good growth", "", "Canopy closing well. No pest damage seen."),
           ("Vigorous", "", "Field recently weeded; soil moisture is adequate.")]
PROBLEMS = [("Slight yellowing", "Possible nitrogen deficiency", "Older leaves are pale near the east border."),
            ("Pest damage", "Leaf feeding by caterpillars", "About 10% of sampled plants were affected."),
            ("Water stress", "Dry soil and leaf rolling", "Irrigation canal flow was low during the visit."),
            ("Weed pressure", "Grassy weeds between rows", "Operator plans manual weeding this week."),
            ("Disease symptoms", "Brown spots on lower leaves", "Samples were set aside for identification."),
            ("Lodging", "Plants flattened after strong wind", "Damage is limited to the low-lying corner.")]
CORRECTIONS = ["Please describe how much of the plot is affected.",
               "Attach a closer photo of the affected leaves.",
               "Confirm the observation date and crop record."]


def uid(*parts):
    return uuid5(NAMESPACE_URL, "project4-full-demo/" + "/".join(map(str, parts)))


def picture(rng, healthy):
    """Draw a small labelled field illustration, so no drawing is passed off as a real photo."""
    image = Image.new("RGB", (640, 480), (150 + rng.randrange(40), 200, 235))
    draw = ImageDraw.Draw(image)
    horizon = rng.randrange(150, 210)
    draw.rectangle((0, horizon, 640, 480), fill=(120, 85 + rng.randrange(20), 55))
    for y in range(horizon + 15, 480, 26):
        size = 5 + (y - horizon) // 18
        for x in range(0, 660, size * 2 + 4):
            color = ((40 + rng.randrange(40), 120 + rng.randrange(70), 45)
                     if healthy or rng.random() > 0.45 else (190, 165 + rng.randrange(30), 60))
            draw.polygon([(x - size, y), (x + size, y), (x + rng.randrange(-3, 4), y - size * 3)], fill=color)
    draw.rectangle((8, 450, 150, 474), fill="black")
    draw.text((16, 456), "DEMO SAMPLE IMAGE", fill="white")
    output = BytesIO()
    image.save(output, "JPEG", quality=80)
    return ContentFile(output.getvalue())


class Command(BaseCommand):
    help = "Add a large fictional demo dataset. Needs --confirm-database and PROJECT4_DEMO_PASSWORD."

    def add_arguments(self, parser):
        parser.add_argument("--confirm-database", required=True, metavar="NAME",
                            help="Must exactly match the connected database, to prevent seeding the wrong one.")

    def handle(self, *args, confirm_database, **options):
        name = str(connection.settings_dict["NAME"])
        if confirm_database != name:
            raise CommandError(f"Connected to '{name}', not '{confirm_database}'. Nothing was changed.")
        if Farm.objects.filter(pk=uid("farm", 0)).exists():
            self.stdout.write("The full demo dataset is already present. Nothing was changed.")
            return
        password = os.environ.get("PROJECT4_DEMO_PASSWORD", "")
        try:
            validate_password(password)
        except ValidationError as exc:
            raise CommandError("Set a stronger PROJECT4_DEMO_PASSWORD: " + " ".join(exc.messages)) from exc

        self.files = []
        try:
            with transaction.atomic():
                self.seed(password)
        except BaseException:
            for path in self.files:
                default_storage.delete(path)
            raise

    def seed(self, password):
        self.rng = random.Random(4)
        self.today = timezone.localdate()
        users = get_user_model().objects
        if not users.filter(is_superuser=True).exists():
            users.create_superuser("demo.admin", password=password, first_name="Demo", last_name="Administrator")
        enumerators = self.people(ENUMERATORS, "Field Enumerator", password)
        operators = self.people(OPERATORS, "Farm Operator", password)
        self.crops, self.observations, self.activities = [], [], []
        self.receipts, self.crop_receipts, self.activity_receipts = [], [], []

        farms = []
        for i in range(48):
            farms.append(Farm(
                id=uid("farm", i), name=f"{FARM_FIRST[i % 12]} {FARM_SECOND[i // 12]}",
                enumerator=enumerators[i % len(enumerators)],
                # The last two farms are newly registered and still await an operator.
                operator=None if i >= 46 else operators[i % len(operators)],
                area=Decimal(self.rng.randrange(400, 4500)).scaleb(-3),
                latitude=demo_location(i)[0],
                longitude=demo_location(i)[1],
                location_accuracy=Decimal(self.rng.randrange(350, 800) if i % 11 == 5
                                          else self.rng.randrange(30, 180)).scaleb(-1),
            ))
        Farm.objects.bulk_create(farms)
        for i, farm in enumerate(farms[:46]):
            self.history(i, farm)

        for model, rows in [(CropRecord, self.crops), (Observation, self.observations),
                            (FieldActivity, self.activities), (Receipt, self.receipts),
                            (CropReceipt, self.crop_receipts), (ActivityReceipt, self.activity_receipts)]:
            model.objects.bulk_create(rows, batch_size=500)
        self.stdout.write(
            f"Demo data ready: {len(enumerators)} enumerators, {len(operators)} operators, {len(farms)} farms, "
            f"{len(self.crops)} crops, {len(self.observations)} observations ({len(self.files)} photos), "
            f"{len(self.activities)} activities including "
            f"{sum(a.activity_type == 'harvest' for a in self.activities)} harvests.")

    def people(self, names, role, password):
        group, _ = Group.objects.get_or_create(name=role)
        people = []
        for full_name in names:
            first, last = full_name.split()
            username = f"demo.{first}.{last}".lower()
            if get_user_model().objects.filter(username=username).exists():
                raise CommandError(f"Account '{username}' already exists. Nothing was changed.")
            user = get_user_model().objects.create_user(username, password=password, first_name=first, last_name=last)
            user.groups.add(group)
            people.append(user)
        return people

    def history(self, i, farm):
        """Consecutive, non-overlapping crop cycles: about 14 months back through one that is growing."""
        rotation, number = ROTATIONS[i % len(ROTATIONS)], 0
        planted = self.today - timedelta(days=430 - (i * 17) % 110)
        while planted <= self.today - timedelta(days=5):
            kind = rotation[number % len(rotation)]
            varieties, days, yield_range, sacks = CROPS[kind]
            expected = planted + timedelta(days=days)
            crop = CropRecord(id=uid("crop", i, number), farm=farm, crop_type=kind,
                              variety=self.rng.choice(varieties), planting_date=planted, expected_harvest_date=expected)
            self.crops.append(crop)
            self.crop_receipts.append(CropReceipt(user=farm.enumerator, change_id=uid("change", crop.id),
                                                  crop=crop, version=1))
            # A few recent cycles passed their expected date with no harvest entry.
            late = self.today - timedelta(days=25) <= expected < self.today and i % 2 == 0
            self.field_work(farm, crop, days)
            harvested = None if late or expected > self.today else self.harvest(farm, crop, yield_range, sacks)
            self.visits(i, farm, crop, harvested or expected)
            if harvested is None:
                break
            planted = max(expected, harvested) + timedelta(days=self.rng.randrange(14, 24))
            number += 1

    def activity(self, farm, crop, kind, day, label, **fields):
        if day > self.today:
            return
        row = FieldActivity(id=uid("activity", crop.id, label), farm=farm, author=farm.operator,
                            activity_type=kind, performed_on=day, **fields)
        row.clean()
        self.activities.append(row)
        self.activity_receipts.append(ActivityReceipt(user=farm.operator, change_id=uid("change", row.id),
                                                      activity=row, version=1, http_status=201))

    def field_work(self, farm, crop, days):
        steps = [("land_preparation", -8), ("planting", 0), ("fertilization", 14), ("fertilization", days // 2)]
        steps += [("irrigation", offset) for offset in range(6, days - 10, 16)]
        for number, (kind, offset) in enumerate(steps):
            jitter = self.rng.randrange(0, 3) if offset > 0 else 0
            self.activity(farm, crop, kind, crop.planting_date + timedelta(days=offset + jitter), number)

    def harvest(self, farm, crop, yield_range, sacks):
        # About one cycle in nine performs badly, so the low-yield report has something to show.
        poor = self.rng.random() < 0.11
        kilos = float(farm.area) * self.rng.uniform(*yield_range) * (0.5 if poor else 1)
        in_sacks = sacks and self.rng.random() < 0.2
        parts = 1 if in_sacks or self.rng.random() < 0.5 else 2
        last = None
        for part in range(parts):
            day = min(crop.expected_harvest_date + timedelta(days=part * 4 + self.rng.randrange(0, 3)), self.today)
            quantity = Decimal(max(1, round(kilos / parts / (50 if in_sacks else 1))))
            self.activity(farm, crop, "harvest", day, f"harvest-{part}", crop_record=crop, quantity=quantity,
                          unit="sacks" if in_sacks else "kg")
            last = day
        return last

    def visits(self, i, farm, crop, end):
        day, number = crop.planting_date + timedelta(days=self.rng.randrange(5, 11)), 0
        # Every eighth farm has had no recent visit.
        limit = min(end, self.today - timedelta(days=20 if i % 8 == 3 else 0))
        while day <= limit:
            self.observe(farm, crop, day, number)
            day += timedelta(days=self.rng.randrange(8, 15))
            number += 1

    def observe(self, farm, crop, day, number):
        age, roll = (self.today - day).days, self.rng.random()
        healthy = self.rng.random() < 0.6
        condition, issues, notes = self.rng.choice(HEALTHY if healthy else PROBLEMS)
        pending = age <= 5 or (age <= 14 and roll < 0.45)
        correction = not pending and age <= 35 and roll < 0.65 and not healthy
        resubmitted = not correction and not healthy and self.rng.random() < 0.15
        # Same version steps as the app: submit 1, review +1, resubmission +1, review +1.
        version = (3 if resubmitted else 1) + (0 if pending else 1)
        row = Observation(
            id=uid("observation", crop.id, number), farm=farm, author=farm.enumerator, crop_record=crop,
            observed_on=day, condition=condition, issues=issues, notes=notes, version=version,
            review_status="pending_review" if pending else "needs_correction" if correction else "approved",
            correction_note=self.rng.choice(CORRECTIONS) if correction else "",
        )
        if age <= 45 or self.rng.random() < 0.08:
            row.photo.name = default_storage.save(
                f"observations/{day:%Y/%m}/demo-{row.id}.jpg", picture(self.rng, healthy))
            self.files.append(row.photo.name)
        self.observations.append(row)
        for submitted, status in [(1, 201), (3, 200)][:2 if resubmitted else 1]:
            self.receipts.append(Receipt(user=farm.enumerator, observation=row, version=submitted, http_status=status,
                                         change_id=uid("change", row.id, submitted)))
