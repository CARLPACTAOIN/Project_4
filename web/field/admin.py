"""Record screens for administrators.

Django admin is the CRUD engine, trimmed to what the farm workflow needs: no bulk actions,
history, permission matrix or group editor. Observations are handled in the review queue
(``field.review``) instead, so they are not registered here.
"""
from decimal import Decimal

from django import forms
from django.contrib import admin
from django.contrib.auth import get_user_model
from django.contrib.auth.admin import UserAdmin
from django.contrib.auth.forms import UserCreationForm
from django.contrib.admin.forms import AdminAuthenticationForm
from django.contrib.auth.models import Group
from django.db import models
from django.db.models import Count, Q
from django.shortcuts import redirect
from django.utils import timezone
from django.urls import reverse
from django.utils.formats import date_format

from .models import CropRecord, Farm, FieldActivity, Observation
from .reports import GPS_ACCURACY_LIMIT_M, VISIT_DUE_DAYS, farms_due_for_visit, overdue_crops
from .templatetags.farm_format import quantity

ADMINISTRATOR, ENUMERATOR, OPERATOR = "Administrator", "Field Enumerator", "Farm Operator"
ROLES = [(ENUMERATOR, ENUMERATOR), (OPERATOR, OPERATOR), (ADMINISTRATOR, ADMINISTRATOR)]

admin.site.site_header = admin.site.site_title = "Linang"
admin.site.index_title = "Records"
# Record screens are reached from the sidebar, so the admin landing pages only redirect.
admin.site.index = lambda request, extra_context=None: redirect("overview")
admin.site.app_index = lambda request, app_label, extra_context=None: redirect("admin:field_farm_changelist")
admin.site.unregister(Group)


class SignInForm(AdminAuthenticationForm):
    error_messages = {
        **AdminAuthenticationForm.error_messages,
        "invalid_login": "That username and password don’t match an administrator account. Both are case-sensitive.",
    }


admin.site.login_form = SignInForm


def role_of(user):
    if user.is_superuser:
        return ADMINISTRATOR
    names = {group.name for group in user.groups.all()}
    return next((role for role, _ in ROLES if role in names), "")


def assign_role(user, role):
    """Give the account exactly one project role (roles are fixed groups, not editable)."""
    user.is_superuser = user.is_staff = role == ADMINISTRATOR
    user.save()
    user.groups.set([] if role == ADMINISTRATOR else [Group.objects.get_or_create(name=role)[0]])


class PlainLabelsForm(forms.ModelForm):
    """Labels without Django's trailing colon, and decimals without padded zeros (2.000 -> 2)."""

    def __init__(self, *args, **kwargs):
        kwargs.setdefault("label_suffix", "")
        super().__init__(*args, **kwargs)
        for name, value in self.initial.items():
            if isinstance(value, Decimal):
                self.initial[name] = format(value.normalize(), "f")


def day(value):
    return date_format(value, "M j, Y") if value else ""


def plural(count, word):
    return f"{count} {word}{'' if count == 1 else 's'}"


def fact(label, value, note="", url=None, tone=""):
    """One entry in a record's summary strip; tone is "" or "warn"."""
    return {"label": label, "value": value, "note": note, "url": url, "tone": tone}


def panel(title, rows, empty, add_url=None, add_label=""):
    """A related-records list beside the form. Rows are dicts: title, note, url, aside, aside_note."""
    return {"title": title, "rows": rows, "empty": empty, "add_url": add_url, "add_label": add_label}


def activity_row(activity):
    harvest = f"{quantity(activity.quantity)} {activity.unit}" if activity.quantity is not None else ""
    by = f"logged by {person(activity.author)}"
    return {"title": activity.get_activity_type_display(), "note": f"{harvest}, {by}" if harvest else by.capitalize(),
            "url": reverse("admin:field_fieldactivity_change", args=[activity.pk]),
            "aside": day(activity.performed_on), "aside_note": ""}


class RecordAdmin(admin.ModelAdmin):
    form = PlainLabelsForm
    actions = None
    empty_value_display = "—"
    save_as_continue = False
    list_per_page = 25
    show_full_result_count = False
    noun = list_title = ""  # Plain-language names shown in headings and buttons.
    list_intro = ""
    add_intro = ""
    # Native date pickers: the admin calendar adds a UTC-offset note that doesn't apply to plain dates.
    formfield_overrides = {models.DateField: {"widget": forms.DateInput(attrs={"type": "date"}, format="%Y-%m-%d")}}  # One line under the title on the add page.

    def record_facts(self, obj):
        """Context the form itself doesn't show, for the strip under the title."""
        return []

    def record_panels(self, obj):
        """Related records listed beside the form."""
        return []

    def changelist_view(self, request, extra_context=None):
        return super().changelist_view(request, {
            "title": self.list_title, "record_noun": self.noun, "list_intro": self.list_intro, **(extra_context or {}),
        })

    def render_change_form(self, request, context, add=False, change=False, form_url="", obj=None):
        context.update(title=f"New {self.noun}" if add else str(obj), subtitle=None,
                       record_noun=self.noun, list_title=self.list_title, add_intro=self.add_intro,
                       record_facts=self.record_facts(obj) if obj else [],
                       record_panels=self.record_panels(obj) if obj else [])
        context["show_save_and_continue"] = False
        context["show_save_and_add_another"] = add and context.get("show_save_and_add_another", True)
        return super().render_change_form(request, context, add, change, form_url, obj)


class FarmForm(PlainLabelsForm):
    class Meta:
        model = Farm
        fields = "__all__"
        labels = {"area": "Area (hectares)"}
        help_texts = {
            "enumerator": "The field enumerator who registers and visits this farm.",
            "operator": "Optional. The farm operator who records activities for this farm.",
            "latitude": "Decimal degrees, for example 14.599512.",
            "longitude": "Decimal degrees, for example 120.984222.",
            "location_accuracy": "Metres, as reported by the device. Above 30 m is low accuracy.",
        }

    def clean(self):
        data = super().clean()
        for field, group in (("enumerator", ENUMERATOR), ("operator", OPERATOR)):
            user = data.get(field)
            if user and not user.groups.filter(name=group).exists():
                self.add_error(field, f"Select a {group}.")
        return data


def person(user):
    """How people appear across the console: their name, falling back to the sign-in name."""
    return (user.get_full_name() or user.get_username()) if user else "—"


def person_column(field, description):
    @admin.display(description=description, ordering=f"{field}__first_name")
    def column(self, obj):
        return person(getattr(obj, field))
    return column


class VisitDueFilter(admin.SimpleListFilter):
    title = "visit due"
    parameter_name = "visit_due"

    def lookups(self, request, model_admin):
        return [("yes", "Not visited recently")]

    def queryset(self, request, queryset):
        if self.value() == "yes":
            return farms_due_for_visit(queryset, timezone.localdate())
        return queryset


class HarvestOverdueFilter(admin.SimpleListFilter):
    title = "harvest overdue"
    parameter_name = "harvest_overdue"

    def lookups(self, request, model_admin):
        return [("yes", "Overdue without a harvest entry")]

    def queryset(self, request, queryset):
        if self.value() == "yes":
            return overdue_crops(queryset, timezone.localdate())
        return queryset


@admin.register(Farm)
class FarmAdmin(RecordAdmin):
    noun, list_title = "farm", "Farms"
    list_intro = "Registered farms, who looks after them, and where they are."
    form = FarmForm
    list_display = ("name", "operator_name", "enumerator_name", "area_display", "crop_count", "gps_accuracy")
    list_filter = (VisitDueFilter,)
    search_fields = ("name", "operator__username", "operator__first_name", "operator__last_name",
                     "enumerator__username", "enumerator__first_name", "enumerator__last_name")
    operator_name = person_column("operator", "Operator")
    enumerator_name = person_column("enumerator", "Enumerator")
    search_help_text = "Search by farm name or assigned person."
    add_intro = "Register a farm and assign the enumerator who visits it. Add crops once the farm is saved."
    fieldsets = (
        ("Farm details", {"fields": (("name", "area"),)}),
        ("People", {"fields": (("enumerator", "operator"),),
                    "description": "Who visits this farm, and who logs its work on their phone."}),
        ("Location", {"fields": (("latitude", "longitude"), "location_accuracy"),
                      "description": "Normally captured on the enumerator's phone during a visit."}),
    )

    def get_queryset(self, request):
        return super().get_queryset(request).select_related("operator", "enumerator").annotate(crops=Count("croprecord"))

    @admin.display(description="Area", ordering="area")
    def area_display(self, farm):
        return f"{quantity(farm.area)} ha" if farm.area is not None else "—"

    @admin.display(description="Crops", ordering="crops")
    def crop_count(self, farm):
        return farm.crops

    @admin.display(description="GPS accuracy", ordering="location_accuracy")
    def gps_accuracy(self, farm):
        if farm.location_accuracy is None:
            return None
        note = " (low accuracy)" if farm.location_accuracy > 30 else ""
        return f"±{quantity(farm.location_accuracy)} m{note}"

    def formfield_for_foreignkey(self, db_field, request, **kwargs):
        group = {"enumerator": ENUMERATOR, "operator": OPERATOR}.get(db_field.name)
        if group:
            kwargs["queryset"] = get_user_model().objects.filter(groups__name=group, is_active=True).order_by("username")
            kwargs["empty_label"] = "No operator yet" if db_field.name == "operator" else f"Choose a {group.lower()}"
        field = super().formfield_for_foreignkey(db_field, request, **kwargs)
        if group and field is not None:
            field.label_from_instance = lambda user: (
                f"{user.get_full_name()} ({user.get_username()})" if user.get_full_name() else user.get_username())
        return field

    def record_facts(self, farm):
        today = timezone.localdate()
        crops = farm.croprecord_set.all()
        upcoming = crops.filter(expected_harvest_date__gte=today).order_by("expected_harvest_date").first()
        count = crops.count()
        last_visit = (Observation.objects.filter(farm=farm, observed_on__lte=today)
                      .order_by("-observed_on").values_list("observed_on", flat=True).first())
        if farm.latitude is None or farm.longitude is None:
            location = fact("Location", "Not captured", "Record it on the next visit", tone="warn")
        elif farm.location_accuracy is None:
            location = fact("Location", "Accuracy unknown", "Treat the pin as approximate", tone="warn")
        elif farm.location_accuracy > GPS_ACCURACY_LIMIT_M:
            location = fact("Location", f"±{quantity(farm.location_accuracy)} m", "Low accuracy", tone="warn")
        else:
            location = fact("Location", f"±{quantity(farm.location_accuracy)} m", "Trusted")
        if last_visit is None:
            visit = fact("Last field visit", "No visits yet", "Due for a visit", tone="warn")
        else:
            ago = (today - last_visit).days
            visit = fact("Last field visit", day(last_visit), "Due for a visit" if ago > VISIT_DUE_DAYS else
                         ("Today" if not ago else f"{plural(ago, 'day')} ago"), tone="warn" if ago > VISIT_DUE_DAYS else "")
        return [
            fact("Crops", plural(count, "crop") if count else "None yet",
                 f"Next harvest {day(upcoming.expected_harvest_date)}" if upcoming else "No harvest ahead"),
            visit,
            location,
        ]

    def record_panels(self, farm):
        rows = [{"title": crop.crop_type, "note": crop.variety,
                 "url": reverse("admin:field_croprecord_change", args=[crop.pk]),
                 "aside": day(crop.expected_harvest_date), "aside_note": "Expected harvest"}
                for crop in farm.croprecord_set.order_by("expected_harvest_date", "crop_type")]
        return [panel("Crops on this farm", rows, "No crops recorded for this farm yet.",
                      f"{reverse('admin:field_croprecord_add')}?farm={farm.pk}", "Add crop")]

    def render_change_form(self, request, context, add=False, change=False, form_url="", obj=None):
        if obj and obj.latitude is not None and obj.longitude is not None:
            accuracy = obj.location_accuracy
            # Same shape as the overview map's points, so field/farm_map.js draws it.
            context["farm_point"] = [{
                "name": obj.name, "lat": float(obj.latitude), "lng": float(obj.longitude),
                "accuracy": float(accuracy) if accuracy is not None else None,
                "trusted": accuracy is not None and accuracy <= GPS_ACCURACY_LIMIT_M,
                "operator": person(obj.operator) if obj.operator else None,
                "area": str(obj.area) if obj.area is not None else None,
                "crop": None, "harvest_date": None, "harvest_soon": False,
                "admin_url": reverse("admin:field_farm_change", args=[obj.pk]),
            }]
            context["gps_accuracy_limit"] = GPS_ACCURACY_LIMIT_M
        return super().render_change_form(request, context, add, change, form_url, obj)


class CropForm(PlainLabelsForm):
    class Meta:
        model = CropRecord
        fields = ("farm", "crop_type", "variety", "planting_date", "expected_harvest_date")
        help_texts = {"crop_type": "For example Rice or Corn. Reports group plantings by this name."}

    def clean(self):
        data = super().clean()
        if data.get("planting_date") and data.get("expected_harvest_date") and data["expected_harvest_date"] < data["planting_date"]:
            self.add_error("expected_harvest_date", "Harvest date must be on or after planting.")
        return data


@admin.register(CropRecord)
class CropAdmin(RecordAdmin):
    noun, list_title = "crop record", "Crop records"
    list_intro = "What is planted on each farm and when it should be ready to harvest."
    form = CropForm
    list_display = ("crop_type", "variety", "farm", "planting_date", "expected_harvest_date")
    list_filter = ("crop_type", HarvestOverdueFilter)
    list_select_related = ("farm",)
    search_fields = ("crop_type", "variety", "farm__name")
    search_help_text = "Search by crop, variety or farm."
    ordering = ("expected_harvest_date", "crop_type")
    add_intro = "Record what was planted on a farm and when it should be ready to harvest."
    schedule = ("Schedule", {"fields": (("planting_date", "expected_harvest_date"),),
                             "description": "Reports flag the crop as overdue if this date passes without a harvest entry."})
    fieldsets = (
        ("Planting", {"fields": ("farm", ("crop_type", "variety"))}),
        schedule,
    )

    def get_fieldsets(self, request, obj=None):
        # Once saved, the farm can't change; the summary strip shows it instead.
        if obj:
            return (("Planting", {"fields": (("crop_type", "variety"),)}), self.schedule)
        return super().get_fieldsets(request, obj)

    def get_readonly_fields(self, request, obj=None):
        return ("farm",) if obj else ()

    def record_facts(self, crop):
        today = timezone.localdate()
        activities = crop.fieldactivity_set.all()
        harvest = activities.filter(activity_type=FieldActivity.Type.HARVEST).order_by("-performed_on").first()
        if harvest:
            status = fact("Status", "Harvested", day(harvest.performed_on))
        elif crop.expected_harvest_date < today:
            late = (today - crop.expected_harvest_date).days
            status = fact("Status", "Harvest overdue", f"{plural(late, 'day')} past the expected date", tone="warn")
        else:
            left = (crop.expected_harvest_date - today).days
            status = fact("Status", "Growing", f"Harvest in {plural(left, 'day')}" if left else "Harvest due today")
        latest = activities.order_by("-performed_on").first()
        count = activities.count()
        return [
            fact("Farm", crop.farm.name, "Set when the crop was recorded",
                 url=reverse("admin:field_farm_change", args=[crop.farm_id])),
            status,
            fact("Activities logged", str(count) if count else "None yet",
                 f"Latest {day(latest.performed_on)}" if latest else "Operators log work from the mobile app"),
        ]

    def record_panels(self, crop):
        activities = crop.fieldactivity_set.select_related("author").order_by("-performed_on")[:8]
        return [panel("Activity on this crop", [activity_row(a) for a in activities],
                      "No activity logged against this crop yet.")]

    def save_model(self, request, obj, form, change):
        # Bump the version so a phone holding the old copy gets a conflict instead of overwriting this edit.
        if change:
            obj.version = CropRecord.objects.select_for_update().get(pk=obj.pk).version + 1
        super().save_model(request, obj, form, change)


@admin.register(FieldActivity)
class ActivityAdmin(RecordAdmin):
    noun, list_title = "field activity", "Field activities"
    list_intro = "Work logged by farm operators on their phones. Correct an entry here if it was recorded wrongly."
    list_display = ("activity_type", "performed_on", "farm", "harvest_amount", "author_name")
    author_name = person_column("author", "Logged by")
    list_filter = ("activity_type",)
    list_select_related = ("farm", "author", "crop_record")
    search_fields = ("farm__name", "author__username", "author__first_name", "author__last_name",
                     "crop_record__crop_type")
    search_help_text = "Search by farm, crop or person."
    ordering = ("-performed_on",)
    readonly_fields = ("farm", "author")
    # Farm and author come from the phone and can't change; the summary strip shows them.
    fieldsets = (
        ("Activity", {"fields": (("activity_type", "performed_on"),)}),
        ("Harvest", {"fields": ("crop_record", ("quantity", "unit")),
                     "description": "Only for harvests. Leave these empty for other activities."}),
    )

    def record_facts(self, activity):
        crop = activity.crop_record
        return [
            fact("Farm", activity.farm.name, url=reverse("admin:field_farm_change", args=[activity.farm_id])),
            fact("Logged by", person(activity.author), "Recorded on their phone"),
            fact("Crop", str(crop) if crop else "Not linked", "" if crop or activity.activity_type != FieldActivity.Type.HARVEST else "Link the harvested crop below",
                 url=reverse("admin:field_croprecord_change", args=[crop.pk]) if crop else None),
        ]

    def record_panels(self, activity):
        others = (FieldActivity.objects.filter(farm_id=activity.farm_id).exclude(pk=activity.pk)
                  .select_related("author").order_by("-performed_on")[:6])
        return [panel("Other activity on this farm", [activity_row(a) for a in others],
                      "Nothing else logged on this farm yet.")]

    def render_change_form(self, request, context, add=False, change=False, form_url="", obj=None):
        response = super().render_change_form(request, context, add, change, form_url, obj)
        if obj:
            response.context_data["title"] = f"{obj.get_activity_type_display()} on {date_format(obj.performed_on, 'M j, Y')}"
        return response

    @admin.display(description="Harvest", ordering="quantity")
    def harvest_amount(self, activity):
        return f"{quantity(activity.quantity)} {activity.unit}" if activity.quantity is not None else "—"

    def has_add_permission(self, request):
        return False  # Farm operators record activities on their phones.

    def formfield_for_foreignkey(self, db_field, request, **kwargs):
        if db_field.name == "crop_record" and (object_id := request.resolver_match.kwargs.get("object_id")):
            kwargs["queryset"] = CropRecord.objects.filter(farm__fieldactivity__pk=object_id)
        return super().formfield_for_foreignkey(db_field, request, **kwargs)

    def save_model(self, request, obj, form, change):
        obj.version = FieldActivity.objects.select_for_update().get(pk=obj.pk).version + 1
        super().save_model(request, obj, form, change)


class AccountForm(PlainLabelsForm):
    role = forms.ChoiceField(choices=ROLES)

    class Meta:
        model = get_user_model()
        fields = ("username", "first_name", "last_name", "is_active")
        labels = {"is_active": "Can sign in"}
        help_texts = {
            "username": "Used to sign in on the web and in the mobile app.",
            "is_active": "Turn off instead of deleting someone who has submitted records.",
        }

    def __init__(self, *args, request_user=None, **kwargs):
        super().__init__(*args, **kwargs)
        self.request_user = request_user
        if self.instance.pk:
            self.initial["role"] = role_of(self.instance)

    def clean(self):
        data = super().clean()
        if self.instance.pk and self.instance.pk == getattr(self.request_user, "pk", None):
            if data.get("role") != ADMINISTRATOR:
                self.add_error("role", "You can't remove your own administrator role.")
            if data.get("is_active") is False:
                self.add_error("is_active", "You can't turn off your own sign-in.")
        return data

    def save(self, commit=True):
        user = super().save(commit=False)
        if commit:
            assign_role(user, self.cleaned_data["role"])
        return user


class AccountCreationForm(UserCreationForm):
    role = forms.ChoiceField(choices=ROLES)

    def __init__(self, *args, **kwargs):
        kwargs.setdefault("label_suffix", "")
        super().__init__(*args, **kwargs)
        self.fields["username"].help_text = "Used to sign in on the web and in the mobile app."

    class Meta(UserCreationForm.Meta):
        model = get_user_model()
        fields = ("username", "first_name", "last_name", "role")

    def save(self, commit=True):
        user = super().save(commit=False)
        if commit:
            assign_role(user, self.cleaned_data["role"])
        return user


class RoleFilter(admin.SimpleListFilter):
    title = "role"
    parameter_name = "role"

    def lookups(self, request, model_admin):
        return ROLES

    def queryset(self, request, queryset):
        if self.value() == ADMINISTRATOR:
            return queryset.filter(is_superuser=True)
        if self.value():
            return queryset.filter(is_superuser=False, groups__name=self.value())
        return queryset


admin.site.unregister(get_user_model())


@admin.register(get_user_model())
class AccountAdmin(RecordAdmin, UserAdmin):
    noun, list_title = "team member", "Team"
    list_intro = "Everyone who can sign in, and the one role each person has."
    form = AccountForm
    add_form = AccountCreationForm
    list_display = ("username", "full_name", "role", "is_active")
    list_filter = (RoleFilter,)
    search_fields = ("username", "first_name", "last_name")
    search_help_text = "Search by username or name."
    ordering = ("username",)
    add_intro = "Create a sign-in for someone on the project. Each person has exactly one role."
    fieldsets = (
        ("Person", {"fields": ("username", ("first_name", "last_name"))}),
        ("Access", {"fields": ("role", "is_active"),
                    "description": "Enumerators register and visit farms, operators log farm work, and administrators use this console."}),
    )
    add_fieldsets = (
        ("Person", {"fields": ("username", ("first_name", "last_name"), "role")}),
        ("Password", {"fields": ("password1", "password2"),
                      "description": "Share this password with the person directly. They can change it after signing in."}),
    )

    def get_queryset(self, request):
        return super().get_queryset(request).prefetch_related("groups")

    def get_form(self, request, obj=None, **kwargs):
        form = super().get_form(request, obj, **kwargs)
        if obj is None:
            return form

        class BoundAccountForm(form):
            def __init__(self, *args, **inner):
                super().__init__(*args, request_user=request.user, **inner)
        return BoundAccountForm

    def record_facts(self, user):
        return [
            fact("Role", role_of(user) or "No role", "One role per person"),
            fact("Sign-in", "Allowed" if user.is_active else "Turned off",
                 "Web and mobile app" if user.is_active else "Can't sign in anywhere", tone="" if user.is_active else "warn"),
            fact("Last signed in", day(user.last_login) or "Never", f"Joined {day(user.date_joined)}"),
        ]

    def record_panels(self, user):
        farms = Farm.objects.filter(Q(enumerator=user) | Q(operator=user)).order_by("name")
        rows = [{"title": farm.name, "note": "Enumerator" if farm.enumerator_id == user.pk else "Operator",
                 "url": reverse("admin:field_farm_change", args=[farm.pk]),
                 "aside": f"{quantity(farm.area)} ha" if farm.area is not None else "", "aside_note": ""}
                for farm in farms]
        return [panel("Farms", rows, "Not assigned to any farm.")]

    @admin.display(description="Name", ordering="first_name")
    def full_name(self, user):
        return user.get_full_name() or "—"

    @admin.display(description="Role")
    def role(self, user):
        return role_of(user) or "No role"

    def save_related(self, request, form, formsets, change):
        super().save_related(request, form, formsets, change)
        assign_role(form.instance, form.cleaned_data["role"])
