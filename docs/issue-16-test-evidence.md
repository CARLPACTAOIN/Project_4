# Issue 16 test evidence

Rehearsal performed on 28 November 2026 using the release APK on the Android emulator, the configured ngrok tunnel, and the local PostgreSQL server.

| Check | Expected | Actual | Result |
| --- | --- | --- | --- |
| Django suite | Activity, harvest, authorization, conflict, report, and observation tests pass | Six tests passed | Pass |
| Flutter checks | Analyzer and existing widget test pass | Both passed | Pass |
| Android release | APK builds and installs | Release build succeeded and installed on emulator-5554 | Pass |
| ngrok sign-in | Assigned farm loads in release APK | Issue 16 Rehearsal appeared with an up-to-date sync status | Pass |
| Offline observation and photo | Saved entry and photo survive reopening offline | Pending entry appeared after force stop and reopening, and its form showed the saved photo | Pass |
| Upload and persistence | One observation and photo reach PostgreSQL and Django | Observation c39b5ee7-a8e1-4434-9d4f-b96a1d5da42d persisted as Pending Review with a photo reference. Django review and the photo endpoint returned HTTP 200 | Pass |
| Review result | Approved status returns to the APK | Django approval returned HTTP 302 and the same observation appeared as Approved in Flutter after sync | Pass |
| Offline activity on release APK | Save and edit an activity, restart, and sync | Land preparation survived restart, was changed offline to irrigation, and synced as e79e7013-32f9-4e40-8cc5-f95c57391c04 | Pass |
| Offline harvest on release APK | Save a harvest against the farm crop and sync it once | A 12.5 kg rice harvest appeared in the activity log and one harvest persisted in PostgreSQL. The report returned HTTP 200 | Pass |
| Remaining activity types on release APK | Exercise planting and fertilization in the installed app | Not exercised in this rehearsal | Not run |
| Supporting device workflows | GPS, account switching, expiry, access revocation, conflict choices, and recovery scenarios | Not exercised in this rehearsal | Not run |

The Django tests use isolated sample data and include duplicate harvest replay, separated kilograms and sacks, invalid harvest values and cross-farm crops, stale activity edits, access changes, author permissions, and administrator deletion.
