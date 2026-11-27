import os

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from field.models import Farm


class Command(BaseCommand):
    help = "Create a sample Field Enumerator, Administrator, and assigned farm."

    @transaction.atomic
    def handle(self, *args, **options):
        users = get_user_model().objects
        for name, admin in [("field.demo", False), ("review.demo", True)]:
            account = users.filter(username=name).first()
            if not account:
                password = os.environ.get("PROJECT4_ADMIN_PASSWORD" if admin else "PROJECT4_FIELD_PASSWORD")
                if not password:
                    raise CommandError("Provide the two demo password environment variables.")
                account = users.create_user(name, password=password, is_staff=admin, is_superuser=admin)
            if not admin:
                group, _ = Group.objects.get_or_create(name="Field Enumerator")
                account.groups.add(group)
                Farm.objects.get_or_create(id="a14d94e3-8c32-4440-96d0-344e29aef434", defaults={"name": "Riverbend Farm", "enumerator": account})
        self.stdout.write("Riverbend Farm demo is ready.")

