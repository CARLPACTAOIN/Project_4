from django.contrib import admin
from django.urls import path
from field import activities, api, auth, openapi, reports, review

urlpatterns = [
    path("", review.overview, name="overview"),
    path("review/", review.review, name="review"),
    path("review/photos/<uuid:record_id>/", review.photo, name="review-photo"),
    path("reports/", reports.summary, name="reports"),
    path("reports/farms.csv", reports.reports_csv, name="reports-csv"),
    path("admin/", admin.site.urls),
    path("api/docs/", openapi.docs, name="api-docs"),
    path("api/openapi.json", openapi.schema, name="api-schema"),
    path("api/v1/auth/login/", auth.Login.as_view()),
    path("api/v1/auth/logout/", auth.Logout.as_view()),
    path("api/v1/sync/scope/", api.Scope.as_view()),
    path("api/v1/farms/", api.Farms.as_view()),
    path("api/v1/farms/<uuid:farm_id>/", api.Farms.as_view()),
    path("api/v1/farms/<uuid:farm_id>/crops/", api.Crops.as_view()),
    path("api/v1/farms/<uuid:farm_id>/crops/<uuid:record_id>/", api.Crops.as_view()),
    path("api/v1/farms/<uuid:farm_id>/field-observations/", api.Observations.as_view()),
    path("api/v1/farms/<uuid:farm_id>/field-observations/<uuid:record_id>/", api.Observations.as_view()),
    path("api/v1/farms/<uuid:farm_id>/field-observations/<uuid:record_id>/photo/", api.ObservationPhoto.as_view()),
    path("api/v1/farms/<uuid:farm_id>/field-activities/", activities.Activities.as_view()),
    path("api/v1/farms/<uuid:farm_id>/field-activities/<uuid:record_id>/", activities.Activities.as_view()),
]
