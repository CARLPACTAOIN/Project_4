# Project 4 MVP Wayfinder Map

The [Project 4 MVP Wayfinder Map on GitHub](https://github.com/CARLPACTAOIN/Project_4/issues/1) tracks the current decisions and dependencies. This file preserves the original publication draft.

## Destination

An implementation-ready specification for the smallest Agricultural Field Data Collection and Farm Monitoring System that satisfies the [Project 4 requirements](../../PROJECT_4_REQUIREMENTS.md) and defines the evidence needed for capstone acceptance.

## Notes

- Use the assignment brief as the scope baseline. Keep each required workflow as simple as the rubric allows.
- Anchor the demonstration on a field enumerator saving a field observation and photo offline in Flutter, synchronizing through DRF after reconnecting, and seeing the Django administrator’s review result back in Flutter. The demonstration must show the record persisted in PostgreSQL.
- Use short supporting checks for farm registration with permission-based GPS capture, crop records, authorized farm operator activities, harvest records, and administrative reports.
- Consult Grilling and Domain Modeling when resolving workflow and terminology decisions.

## Decisions so far

<!-- Add one linked line per resolved child issue. -->

## Not yet specified

- How the records, permissions, review, and synchronization decisions translate into database relationships, API contracts, and migration constraints.
- Which screens and mobile states need wireframes once the role, offline, and review workflows are clear.
- How to sequence the build and supporting documentation once the data contracts and deployment path are defined.

## Out of scope

- Optional enhancements beyond the assignment requirements, including map visualization, automated alerts, and advanced analytics. Revisit these after the required release works.
- Application implementation and release execution. This map ends at the specification and handoff.

---

## GitHub child issue drafts

The **Blocked by** lines show the dependencies specified when the child issues were published. Check the live map for their current status.

### Define Farm Access and Role Permissions

Label `wayfinder:grilling`

#### Question

How are farm operators and field enumerators associated with a farm, and which records can each of the three roles create, view, change, or review? Decide who can register a farm and assign or reassign access. Cover a newly registered farm and an operator attempting to open another operator’s records.

### Define the Minimum Records and Reports

Label `wayfinder:grilling`

#### Question

What inputs and validation are necessary for the required farm, crop, observation, activity, and harvest records, and what should the three administrative reports count or summarize? Decide how farm area and GPS coordinates are recorded, how an observation relates to a farm or crop, whether recording a harvest also creates a harvest activity, and how harvest summaries handle different units.

### Define Observation Review and Corrections

Label `wayfinder:grilling`

**Blocked by** Define Farm Access and Role Permissions, and Define the Minimum Records and Reports

#### Question

What is the smallest administrative review workflow that satisfies the brief? Decide which submitted records require review, what an administrator can do when an observation is complete or needs correction, who can make that correction, and what outcome Flutter shows after synchronization.

### Define Offline Access and Session Expiry

Label `wayfinder:grilling`

**Blocked by** Define Farm Access and Role Permissions

#### Question

After an online sign-in, what can a field enumerator or operator see and record offline? Decide how the app handles expired credentials, sign-out, and a different account using the same device. Cover what happens to pending work if the user must sign in again or loses access to the farm while disconnected.

### Define Synchronization and Conflict Resolution

Label `wayfinder:grilling`

**Blocked by** Define Observation Review and Corrections, and Define Offline Access and Session Expiry

#### Question

What must Flutter queue, what must DRF acknowledge, and what can the app retry safely after reconnection? Decide how to prevent duplicates after a lost acknowledgment, recover an observation whose photo upload fails, and detect and resolve a conflicting edit to a record already changed on the server.

### Choose the MVP Deployment Setup

Label `wayfinder:grilling`

#### Question

Which available setup can host Django and PostgreSQL, retain uploaded photos, and provide a reachable endpoint for the release APK during evaluation? Decide which hosting, budget, access, and deadline constraints apply and what availability the evaluator needs.

### Define Capstone Acceptance Evidence

Label `wayfinder:grilling`

**Blocked by** Define Synchronization and Conflict Resolution, and Choose the MVP Deployment Setup

#### Question

What observable result and test evidence will demonstrate that the MVP meets each required workflow and submission item? Define the expected Django and Flutter states for the observation demo, the supporting checks for GPS and photo capture, role permissions, activities, harvest and reports, and the evidence for reconnection, retry, conflicts, and the installed APK against the deployed backend.
