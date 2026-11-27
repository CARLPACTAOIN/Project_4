from django.contrib import admin
from django.contrib.auth.admin import UserAdmin
from django.contrib.auth.forms import UserCreationForm
from django.contrib.auth.models import Group
from django.contrib.auth import get_user_model
from django import forms
from .models import Farm, CropRecord, FieldActivity, Observation

admin.site.index_template = "field/admin_index.html"


class FarmForm(forms.ModelForm):
    class Meta:
        model = Farm
        fields = "__all__"

    def clean(self):
        data = super().clean()
        for field, group in (("enumerator", "Field Enumerator"), ("operator", "Farm Operator")):
            user = data.get(field)
            if user and not user.groups.filter(name=group).exists():
                self.add_error(field, f"Select a {group}.")
        return data


@admin.register(Farm)
class FarmAdmin(admin.ModelAdmin):
    form = FarmForm
    list_display = ("name", "enumerator", "operator")
    search_fields = ("name",)


class CropForm(forms.ModelForm):
    class Meta:
        model = CropRecord
        fields = "__all__"

    def clean(self):
        data = super().clean()
        if data.get("planting_date") and data.get("expected_harvest_date") and data["expected_harvest_date"] < data["planting_date"]:
            self.add_error("expected_harvest_date", "Harvest date must be on or after planting.")
        return data


@admin.register(CropRecord)
class CropAdmin(admin.ModelAdmin):
    form = CropForm

    def get_readonly_fields(self, request, obj=None):
        return ("farm",) if obj else ()


@admin.register(FieldActivity)
class ActivityAdmin(admin.ModelAdmin):
    list_display = ("activity_type", "performed_on", "farm", "author")
    readonly_fields = ("farm", "author", "version")

    def has_add_permission(self, request):
        return False

    def save_model(self, request, obj, form, change):
        obj.version = FieldActivity.objects.select_for_update().get(pk=obj.pk).version + 1
        super().save_model(request, obj, form, change)


class ObservationForm(forms.ModelForm):
    class Meta:
        model = Observation
        fields = "__all__"

    def clean(self):
        data = super().clean()
        if data.get("crop_record") and data.get("farm") and data["crop_record"].farm_id != data["farm"].id:
            self.add_error("crop_record", "Crop record must belong to the same farm.")
        return data


@admin.register(Observation)
class ObservationAdmin(admin.ModelAdmin):
    form = ObservationForm


class SingleRoleUserForm(forms.ModelForm):
    class Meta:
        model = get_user_model()
        fields = "__all__"

    def clean(self):
        data = super().clean()
        groups = data.get("groups")
        if groups is not None and groups.filter(name__in=["Field Enumerator", "Farm Operator"]).count() + bool(data.get("is_superuser")) != 1:
            raise forms.ValidationError("Assign exactly one project role.")
        return data


class AccountCreationForm(UserCreationForm):
    role = forms.ChoiceField(choices=[("Field Enumerator", "Field Enumerator"), ("Farm Operator", "Farm Operator"), ("Administrator", "Administrator")])

    class Meta(UserCreationForm.Meta):
        model = get_user_model()
        fields = ("username", "role")

    def save(self, commit=True):
        user = super().save(commit=False)
        user.is_superuser = self.cleaned_data["role"] == "Administrator"
        user.is_staff = user.is_superuser
        if commit:
            user.save()
            if not user.is_superuser:
                group, _ = Group.objects.get_or_create(name=self.cleaned_data["role"])
                user.groups.add(group)
        return user


admin.site.unregister(get_user_model())


@admin.register(get_user_model())
class AccountAdmin(UserAdmin):
    form = SingleRoleUserForm
    add_form = AccountCreationForm
    add_fieldsets = ((None, {"fields": ("username", "role", "password1", "password2")}),)

    def save_related(self, request, form, formsets, change):
        super().save_related(request, form, formsets, change)
        if not change and form.cleaned_data["role"] != "Administrator":
            group, _ = Group.objects.get_or_create(name=form.cleaned_data["role"])
            form.instance.groups.add(group)
