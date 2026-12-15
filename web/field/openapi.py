"""OpenAPI 3 description of the mobile API. test_api_contract checks it against the routes."""
from django.http import JsonResponse
from django.shortcuts import render

UUID = {"type": "string", "format": "uuid"}
DATE = {"type": "string", "format": "date"}
TEXT = {"type": "string"}
COUNT = {"type": "integer", "minimum": 1}
DECIMAL = {"type": "string", "format": "decimal"}
FARM_ID = "6f1c1c0e-7d1e-4c0e-9a55-0d5f3d1b2a10"
CROP_ID = "0b9d7c52-4f0b-4d42-8f0c-5f9c4b1a7e21"
OBSERVATION_ID = "c39b5ee7-a8e1-4434-9d4f-b96a1d5da42d"
ACTIVITY_ID = "e79e7013-32f9-4e40-8cc5-f95c57391c04"
CHANGE_ID = "8d2f3a64-19a5-4b7e-a3c1-6c7d8e9f0a12"

FARM = {"id": FARM_ID, "name": "Maligaya Farm", "area": "1.250", "latitude": "15.600000",
        "longitude": "120.900000", "location_accuracy": "4.5"}
CROP = {"id": CROP_ID, "crop_type": "Rice", "variety": "NSIC Rc222",
        "planting_date": "2026-08-01", "expected_harvest_date": "2026-11-21"}
OBSERVATION = {"observed_on": "2026-11-20", "condition": "Pest damage",
               "issues": "Leaf feeding", "notes": "About 10% of plants", "crop_record": CROP_ID}
ACTIVITY = {"performed_on": "2026-11-28", "activity_type": "harvest", "crop_record": CROP_ID,
            "quantity": "12.500", "unit": "kg"}
CHANGE = {"change_id": CHANGE_ID}
EDIT = {**CHANGE, "base_version": 1}


def obj(required=(), **properties):
    return {"type": "object", "properties": properties, **({"required": list(required)} if required else {})}


def ref(name):
    return {"$ref": f"#/components/schemas/{name}"}


def nullable(schema):
    return {**schema, "nullable": True}


STATUS = {"type": "string", "enum": ["pending_review", "needs_correction", "approved"]}
KIND = {"type": "string", "enum": ["land_preparation", "planting", "fertilization", "irrigation", "harvest"]}
FARM_WRITE = {"id": UUID, "name": {**TEXT, "maxLength": 120}, "area": DECIMAL, "latitude": DECIMAL,
              "longitude": DECIMAL, "location_accuracy": nullable(DECIMAL)}
CROP_WRITE = {"id": UUID, "crop_type": {**TEXT, "maxLength": 120}, "variety": {**TEXT, "maxLength": 120},
              "planting_date": DATE, "expected_harvest_date": DATE}
OBSERVATION_WRITE = {"observed_on": DATE, "condition": {**TEXT, "maxLength": 160}, "issues": TEXT, "notes": TEXT,
                     "crop_record": nullable(UUID), "photo": {"type": "string", "format": "binary"}}
ACTIVITY_WRITE = {"performed_on": DATE, "activity_type": KIND, "crop_record": nullable(UUID),
                  "quantity": nullable(DECIMAL), "unit": {**TEXT, "nullable": True, "enum": ["kg", "sacks", None]}}
NEW = {"change_id": UUID}
CHANGED = {"change_id": UUID, "base_version": COUNT}


def body(schema, example=None, kind="application/json"):
    return {"content": {kind: {"schema": schema, **({"example": example} if example is not None else {})}}}


def multipart(name, example):
    request = body(ref(name), example)
    request["content"].update(body(ref(name), example, "multipart/form-data")["content"])
    return request


def reply(description, schema=None, example=None):
    return {"description": description, **(body(schema, example) if schema else {})}


def problem(code, message, **extra):
    return reply(f"`{code}`", ref("Error"), {"code": code, "message": message, **extra})


ERRORS = {
    "400": problem("validation_error", "Check the highlighted fields.", fields={"condition": ["This field is required."]}),
    "401": problem("session_invalid", "Sign in again to sync."),
    "403": problem("farm_access_lost", "Farm access has changed."),
    "404": problem("record_not_found", "Record unavailable."),
    "503": problem("photo_unavailable", "Photo could not be stored. Retry the upload."),
}


def errors(*statuses):
    return {status: ERRORS[status] for status in statuses}


def conflict(record):
    return {"409": problem("version_conflict", "This record changed.", current=record)}


def acknowledge(record_id, status, version=1):
    return {status: reply("Saved. Repeating the same change_id returns this acknowledgment.", ref("Acknowledgment"),
                          {**CHANGE, "record_id": record_id, "version": version})}


def parameter(name, where="path", schema=UUID):
    return {"name": name, "in": where, "required": where == "path", "schema": schema}


def operation(tag, summary, responses, request=None, query=(), public=False, description=""):
    return {"tags": [tag], "summary": summary, "responses": responses,
            **({"description": description} if description else {}),
            **({"requestBody": {"required": True, **request}} if request else {}),
            **({"parameters": list(query)} if query else {}),
            **({"security": []} if public else {})}


def listing(tag, name, example, *query):
    page = obj(count={"type": "integer"}, next=nullable(TEXT), previous=nullable(TEXT),
               results={"type": "array", "items": ref(name)})
    return operation(tag, f"List {tag.lower()}", {
        "200": reply("Up to 50 records per page", page, {"count": 1, "next": None, "previous": None, "results": [example]}),
        **errors("401", "403", "404"),
    }, query=[parameter("page", "query", COUNT), *query],
        description="A page number outside the results returns 404.")


def detail(tag, name, example):
    return operation(tag, "Read one record", {"200": reply("The record", ref(name), example), **errors("401", "403", "404")})


def remove(tag):
    return operation(tag, "Delete (Administrator only)", {
        "204": reply("Deleted"), **errors("401", "403", "404"),
        "409": problem("record_in_use", "Remove dependent records first."),
    })


def document():
    farm = {**FARM, "operator_name": "Ramon Cruz", "enumerator_name": "Ana Reyes"}
    crop = {**CROP, "version": 1}
    seen = {**OBSERVATION, "id": OBSERVATION_ID, "has_photo": True, "author_id": 2,
            "review_status": "pending_review", "correction_note": "", "version": 1}
    work = {**ACTIVITY, "id": ACTIVITY_ID, "author_id": 8, "version": 1}
    search = parameter("search", "query", TEXT)
    one = "/api/v1/farms/{farm_id}/"
    paths = {
        "/api/v1/auth/login/": {"post": operation("Account", "Sign in", {
            "200": reply("A seven-day bearer token", ref("Session"), {
                "token": "example-token", "expires_at": "2026-12-06T08:00:00Z", "account_id": 2, "role": "Field Enumerator"}),
            "401": problem("session_invalid", "Check your username and password."),
        }, body(ref("Credentials"), {"username": "demo.ana.reyes", "password": "your-password"}), public=True)},
        "/api/v1/auth/logout/": {"post": operation("Account", "Sign out and revoke the token", {
            "204": reply("Signed out"), **errors("401")})},
        "/api/v1/sync/scope/": {"get": operation("Sync", "List every farm ID the account can open", {
            "200": reply("Authorized farms", obj(farm_ids={"type": "array", "items": UUID}), {"farm_ids": [FARM_ID]}),
            **errors("401")})},
        "/api/v1/farms/": {
            "get": listing("Farms", "Farm", farm, search),
            "post": operation("Farms", "Register a farm (Field Enumerator)", {
                "201": reply("Registered", ref("Farm"), farm),
                "200": reply("Already registered with the same details", ref("Farm"), farm),
                **errors("400", "401", "403")}, body(ref("FarmWrite"), FARM),
                description="The registering enumerator is assigned automatically.")},
        one: {
            "get": detail("Farms", "Farm", farm),
            "patch": operation("Farms", "Edit a farm (assigned Field Enumerator)", {
                "200": reply("Saved", ref("Farm"), farm), **errors("400", "401", "403")},
                body(obj(**FARM_WRITE), {"name": "Maligaya Farm North"})),
            "delete": remove("Farms")},
        one + "crops/": {
            "get": listing("Crops", "Crop", crop, search),
            "post": operation("Crops", "Add a crop record (assigned Field Enumerator)", {
                "201": reply("Saved", ref("Crop"), crop),
                "200": reply("Already saved. A repeated change_id returns only id and version.", ref("Crop"),
                             {"id": CROP_ID, "version": 1}),
                **errors("400", "401", "403")},
                body(obj(["change_id", *CROP_WRITE], **NEW, **CROP_WRITE), {**CHANGE, **CROP}))},
        one + "crops/{record_id}/": {
            "get": detail("Crops", "Crop", crop),
            "patch": operation("Crops", "Edit a crop record (assigned Field Enumerator)", {
                "200": reply("Saved. A repeated change_id returns only id and version.", ref("Crop"), {**crop, "version": 2}),
                **errors("400", "401", "403", "404"), **conflict({**crop, "version": 2})},
                body(obj(["change_id", "base_version"], **CHANGED, **CROP_WRITE), {**EDIT, "variety": "NSIC Rc216"})),
            "delete": remove("Crops")},
        one + "field-observations/": {
            "get": listing("Observations", "Observation", seen, search, parameter("status", "query", STATUS)),
            "post": operation("Observations", "Submit an observation (assigned Field Enumerator)", {
                **acknowledge(OBSERVATION_ID, "201"), **errors("400", "401", "403", "503")},
                multipart("ObservationCreate", {**CHANGE, "id": OBSERVATION_ID, **OBSERVATION}),
                description="Use multipart/form-data to send a photo. The observation enters Pending Review.")},
        one + "field-observations/{record_id}/": {
            "get": detail("Observations", "Observation", seen),
            "patch": operation("Observations", "Resubmit a returned observation (its author)", {
                **acknowledge(OBSERVATION_ID, "200", 3), **errors("400", "401", "403", "404", "503"), **conflict(seen)},
                multipart("ObservationEdit", {**CHANGE, "base_version": 2, "notes": "Two rows near the east border"}),
                description="Allowed only while the status is Needs Correction. Omitting photo keeps the current one.")},
        one + "field-observations/{record_id}/photo/": {"get": operation("Observations", "Download the photo", {
            "200": {"description": "The stored image",
                    "content": {"image/*": {"schema": {"type": "string", "format": "binary"}}}},
            **errors("401", "403", "404")})},
        one + "field-activities/": {
            "get": listing("Activities", "Activity", work, parameter("type", "query", KIND)),
            "post": operation("Activities", "Record an activity or harvest (assigned Farm Operator)", {
                **acknowledge(ACTIVITY_ID, "201"), **errors("400", "401", "403")},
                body(obj(["change_id", "id", "performed_on", "activity_type"], **NEW, id=UUID, **ACTIVITY_WRITE),
                     {**CHANGE, "id": ACTIVITY_ID, **ACTIVITY}),
                description="crop_record, quantity and unit are required for a harvest and not allowed otherwise.")},
        one + "field-activities/{record_id}/": {
            "get": detail("Activities", "Activity", work),
            "patch": operation("Activities", "Edit an activity (its author)", {
                **acknowledge(ACTIVITY_ID, "200", 2), **errors("400", "401", "403", "404"),
                **conflict({**work, "version": 2})},
                body(obj(["change_id", "base_version"], **CHANGED, **ACTIVITY_WRITE), {**EDIT, "quantity": "14.000"})),
            "delete": operation("Activities", "Delete (Administrator only)", {
                "204": reply("Deleted"), **errors("401", "403", "404")})},
    }
    for path, methods in paths.items():
        names = [name for name in ("farm_id", "record_id") if "{" + name + "}" in path]
        if names:
            methods["parameters"] = [parameter(name) for name in names]
    observation_read = {key: value for key, value in OBSERVATION_WRITE.items() if key != "photo"}
    return {
        "openapi": "3.0.3",
        "info": {"title": "Linang field API", "version": "1.0.0",
                 "description": "Endpoints used by the Flutter app. Sign in, choose Authorize, and paste the token."},
        "security": [{"bearer": []}],
        "paths": paths,
        "components": {
            "securitySchemes": {"bearer": {"type": "http", "scheme": "bearer"}},
            "schemas": {
                "Credentials": obj(["username", "password"], username=TEXT, password={**TEXT, "format": "password"}),
                "Session": obj(token=TEXT, expires_at={**TEXT, "format": "date-time"},
                               account_id={"type": "integer"}, role=TEXT),
                "Error": obj(["code", "message"], code=TEXT, message=TEXT,
                             fields={"type": "object"}, current={"type": "object"}),
                "Acknowledgment": obj(["change_id", "record_id", "version"], change_id=UUID, record_id=UUID, version=COUNT),
                "FarmWrite": obj(["id", "name", "area", "latitude", "longitude"], **FARM_WRITE),
                "Farm": obj(**FARM_WRITE, operator_name=nullable(TEXT), enumerator_name=TEXT),
                "Crop": obj(**CROP_WRITE, version=COUNT),
                "ObservationCreate": obj(["change_id", "id", "observed_on", "condition"], **NEW, id=UUID, **OBSERVATION_WRITE),
                "ObservationEdit": obj(["change_id", "base_version"], **CHANGED, **OBSERVATION_WRITE),
                "Observation": obj(id=UUID, **observation_read, has_photo={"type": "boolean"},
                                   author_id={"type": "integer"}, review_status=STATUS, correction_note=TEXT, version=COUNT),
                "Activity": obj(id=UUID, **ACTIVITY_WRITE, author_id={"type": "integer"}, version=COUNT),
            },
        },
    }


def schema(request):
    return JsonResponse(document())


def docs(request):
    return render(request, "field/api_docs.html")
