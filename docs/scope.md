# Project scope

Based on the [assignment brief](../PROJECT_4_REQUIREMENTS.md).

## Problem statement

Enumerators and farm operators work where mobile signal is unreliable. Without offline capture, farm records are delayed, lost or entered twice, and office staff cannot tell which are complete. Administrators need one reviewed source for farms, crops, field work and harvests.

## Objectives and measures

| Objective | Measured by |
| --- | --- |
| Build a structured farm and observation database | Related records in PostgreSQL, with constraints that reject invalid areas, coordinates, dates, statuses and harvests |
| Collect data offline on Android | A record and its photo remain on the phone after it is closed and reopened offline |
| Exchange data securely and reliably | Repeating an upload creates one record; a stale edit returns a conflict; an unassigned account is refused |
| Support GPS-referenced monitoring | Farm location and accuracy captured with permission and shown on the overview map |
| Provide farm, crop and harvest reports | Totals by farm, crop and unit, with kilograms and sacks kept separate, exportable to CSV |

## In scope

- Three roles: Administrator, Field Enumerator, Farm Operator.
- Farm registry, crop records, observations with photos, activities and harvests.
- Offline SQLite storage, sync queue, retry, duplicate prevention and conflict resolution.
- Web review, account and assignment management, map, and reports.

## Out of scope

Automated alerts, iOS, store distribution, payments, weather or satellite data, and conversion between sacks and kilograms.

## Constraints

The server and PostgreSQL run on one local machine, reached by phones through an HTTPS tunnel. First sign-in needs a connection. Photos are kept in the server's file storage.
