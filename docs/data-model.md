# ERD and data dictionary

## Entity Relationship Diagram

```mermaid
erDiagram
    USER ||--o{ SESSION : "signs in"
    USER }o--o{ GROUP : "has role"
    USER ||--o{ FARM : "enumerates"
    USER |o--o{ FARM : "operates"
    FARM ||--o{ CROP_RECORD : has
    FARM ||--o{ OBSERVATION : has
    FARM ||--o{ FIELD_ACTIVITY : has
    CROP_RECORD |o--o{ OBSERVATION : "concerns"
    CROP_RECORD |o--o{ FIELD_ACTIVITY : "is harvested by"
    USER ||--o{ OBSERVATION : authors
    USER ||--o{ FIELD_ACTIVITY : authors
    OBSERVATION ||--o{ RECEIPT : acknowledges
    CROP_RECORD ||--o{ CROP_RECEIPT : acknowledges
    FIELD_ACTIVITY ||--o{ ACTIVITY_RECEIPT : acknowledges
    USER ||--o{ RECEIPT : sends
    USER ||--o{ CROP_RECEIPT : sends
    USER ||--o{ ACTIVITY_RECEIPT : sends
```

## PostgreSQL data dictionary

PK is primary key, FK foreign key. Foreign keys between field records prevent deletion of a record in use; sessions and receipts are deleted with their parent.

### field_farm

| Column | Type | Null | Meaning and rule |
| --- | --- | --- | --- |
| id | uuid PK | No | Created on the phone |
| name | varchar(120) | No | Farm name |
| enumerator_id | FK user | No | Assigned Field Enumerator |
| operator_id | FK user | Yes | Assigned Farm Operator |
| area | numeric(12,3) | Yes | Hectares, above 0 |
| latitude | numeric(9,6) | Yes | -90 to 90 |
| longitude | numeric(9,6) | Yes | -180 to 180 |
| location_accuracy | numeric(7,1) | Yes | GPS accuracy in metres, 0 or more |

The API requires area and coordinates for a registration; null is possible only for records created elsewhere.

### field_croprecord

| Column | Type | Null | Meaning and rule |
| --- | --- | --- | --- |
| id | uuid PK | No | One planting |
| farm_id | FK farm | No | Farm planted |
| crop_type, variety | varchar(120) | No | Crop and variety |
| planting_date | date | No | Date planted |
| expected_harvest_date | date | No | On or after planting |
| version | integer | No | Increases on each edit, for conflict detection |

### field_observation

| Column | Type | Null | Meaning and rule |
| --- | --- | --- | --- |
| id | uuid PK | No | Created on the phone |
| farm_id | FK farm | No | Farm observed |
| author_id | FK user | No | Enumerator who recorded it |
| crop_record_id | FK crop | Yes | Must be on the same farm (checked by the API) |
| observed_on | date | No | Date of visit |
| condition | varchar(160) | No | Condition seen |
| issues, notes | text | No | May be blank |
| photo | varchar(100) | No | Path of the stored photo, blank if none |
| review_status | varchar(20) | No | pending_review, needs_correction or approved |
| correction_note | text | No | Administrator's note, blank unless correction is needed |
| version | integer | No | Increases on each edit or decision |

### field_fieldactivity

| Column | Type | Null | Meaning and rule |
| --- | --- | --- | --- |
| id | uuid PK | No | Created on the phone |
| farm_id | FK farm | No | Farm worked |
| author_id | FK user | No | Operator who recorded it |
| performed_on | date | No | Date of work |
| activity_type | varchar(20) | No | land_preparation, planting, fertilization, irrigation or harvest |
| crop_record_id | FK crop | Yes | Required for a harvest, otherwise null |
| quantity | numeric(12,3) | Yes | Required for a harvest and above 0, otherwise null |
| unit | varchar(5) | Yes | kg or sacks for a harvest, otherwise null |
| version | integer | No | Increases on each edit |

### field_session

| Column | Type | Null | Meaning and rule |
| --- | --- | --- | --- |
| digest | varchar(64) PK | No | SHA-256 of the token |
| user_id | FK user | No | Signed-in account |
| expires_at | timestamptz | No | Seven days after sign-in |

### field_receipt, field_cropreceipt, field_activityreceipt

| Column | Type | Null | Meaning and rule |
| --- | --- | --- | --- |
| id | bigint PK | No | Generated |
| user_id | FK user | No | Sender; unique together with change_id |
| change_id | uuid | No | Identifies one submitted change |
| observation_id, crop_id or activity_id | FK | No | Record changed |
| version | integer | No | Version acknowledged |
| http_status | smallint | No | Status acknowledged (not in field_cropreceipt) |

Accounts and roles use Django's `auth_user` and `auth_group`. The groups are `Field Enumerator` and `Farm Operator`; an Administrator is a superuser.

## Phone (SQLite)

| Table | Contents |
| --- | --- |
| farms, crops, records, activities | Copies of authorized farms, crops, observations and activities (JSON in `data`) |
| pending | Unsent observations with change ID, photo, state and message |
| changes | Other unsent changes with kind, state and message |
| metadata | Key and value settings such as the last sync time |
