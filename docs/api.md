# API endpoints

Interactive documentation with sample requests and responses is at `/api/docs/`. The OpenAPI file is at `/api/openapi.json` and can be imported into Postman.

All paths start with `/api/v1/`. Except for sign-in, send `Authorization: Bearer <token>`. `{farm}` and `{id}` are UUIDs.

| Method and path | Who | Purpose |
| --- | --- | --- |
| POST `auth/login/` | Anyone with a role | Get a seven-day token |
| POST `auth/logout/` | Signed in | Revoke the token |
| GET `sync/scope/` | Signed in | All authorized farm IDs |
| GET `farms/` | Signed in | List; `search` by name |
| POST `farms/` | Enumerator | Register |
| GET `farms/{farm}/` | Assigned | Read |
| PATCH `farms/{farm}/` | Assigned enumerator | Edit |
| DELETE `farms/{farm}/` | Administrator | Delete |
| GET `farms/{farm}/crops/` | Assigned | List; `search` by crop type |
| POST `farms/{farm}/crops/` | Assigned enumerator | Add |
| GET, PATCH `farms/{farm}/crops/{id}/` | Assigned; enumerator to edit | Read, edit |
| DELETE `farms/{farm}/crops/{id}/` | Administrator | Delete |
| GET `farms/{farm}/field-observations/` | Assigned | List; `status`, `search` by condition |
| POST `farms/{farm}/field-observations/` | Assigned enumerator | Submit, multipart if a photo is attached |
| GET `farms/{farm}/field-observations/{id}/` | Assigned | Read |
| PATCH `farms/{farm}/field-observations/{id}/` | Author, when correction is needed | Resubmit |
| GET `farms/{farm}/field-observations/{id}/photo/` | Assigned | Download the photo |
| GET `farms/{farm}/field-activities/` | Assigned | List; `type` |
| POST `farms/{farm}/field-activities/` | Assigned operator | Record work or a harvest |
| GET, PATCH `farms/{farm}/field-activities/{id}/` | Assigned; author to edit | Read, edit |
| DELETE `farms/{farm}/field-activities/{id}/` | Administrator | Delete |

Administrators can read every farm. Lists return 50 records per page with `count`, `next`, `previous` and `results`.

## Writing records

Crop, observation and activity writes send a `change_id`; creates also send `id`, and edits send `base_version`. Repeating a `change_id` returns the first acknowledgment without saving again. Observations and activities answer with `change_id`, `record_id` and `version`. Crops answer with the crop record, or `id` and `version` on a repeat.

```http
POST /api/v1/farms/6f1c1c0e-7d1e-4c0e-9a55-0d5f3d1b2a10/field-activities/
Authorization: Bearer <token>
Content-Type: application/json

{"change_id": "8d2f3a64-19a5-4b7e-a3c1-6c7d8e9f0a12", "id": "e79e7013-32f9-4e40-8cc5-f95c57391c04",
 "performed_on": "2026-11-28", "activity_type": "harvest",
 "crop_record": "0b9d7c52-4f0b-4d42-8f0c-5f9c4b1a7e21", "quantity": "12.500", "unit": "kg"}
```

```http
HTTP/1.1 201 Created

{"change_id": "8d2f3a64-19a5-4b7e-a3c1-6c7d8e9f0a12", "record_id": "e79e7013-32f9-4e40-8cc5-f95c57391c04", "version": 1}
```

## Errors

Every error has `code` and `message`.

| Status | Code | Meaning |
| --- | --- | --- |
| 400 | validation_error | Invalid data; `fields` lists problems where known |
| 401 | session_invalid | Sign in again |
| 403 | farm_access_lost | The account is not assigned to this farm |
| 403 | forbidden | The role, authorship or review status does not allow it |
| 404 | record_not_found | No such record or page |
| 405 | method_not_allowed | Not supported at this URL |
| 409 | version_conflict | A newer version exists; `current` contains it |
| 409 | record_in_use | Dependent records must be removed first |
| 415 | unsupported_media_type | Use JSON, form or multipart data |
| 503 | photo_unavailable | Photo could not be stored; retry |
