# Use-case model

```mermaid
flowchart LR
    E([Field Enumerator]) --> U1(Sign in)
    E --> U2(Register or edit a farm with GPS)
    E --> U3(Maintain crop records)
    E --> U4(Record an observation)
    E --> U5(Correct and resubmit)
    E --> U6(Sync and resolve conflicts)
    O([Farm Operator]) --> U1
    O --> U7(View assigned farm records)
    O --> U8(Record an activity or harvest)
    O --> U6
    A([Administrator]) --> U9(Manage accounts and assignments)
    A --> U10(Review observations)
    A --> U11(View and export reports)
    A --> U12(Edit or delete records)
```

## Essential descriptions

| Use case | Precondition | Main flow | Exceptions | Result |
| --- | --- | --- | --- | --- |
| Sign in | Account has one role | Enter credentials; server returns a seven-day token kept in secure storage | Wrong credentials; no connection | Assigned farms appear |
| Register a farm | Enumerator | Enter name and area, allow location, capture GPS, save | Permission refused; invalid values | Farm queued, then assigned to the enumerator |
| Maintain crop records | Assigned enumerator | Enter crop, variety, planting and expected harvest dates | Harvest date precedes planting; stale version | Crop record saved with a new version |
| Record an observation | Assigned enumerator | Enter date and condition, optionally crop, issues, notes and photo | Invalid field; photo cannot be stored | Pending Review after upload |
| Correct and resubmit | Own observation is Needs Correction | Read the note, edit, resubmit | Access lost; stale version | Pending Review again, photo kept unless replaced |
| Record an activity or harvest | Assigned operator | Choose a type and date; a harvest also needs crop, quantity and unit | Crop from another farm; quantity not positive | One entry in the log, counted once in reports |
| Sync | Signed in | App checks access, uploads the queue, refreshes records | No connection: retry. Expired session: sign in again. Access lost: Blocked | Acknowledged changes leave the queue |
| Resolve a conflict | Server holds a newer version | Compare, then accept the server copy or reapply the edit | Editing no longer permitted | Phone and server agree |
| Review observations | Administrator | Open the observation and photo; approve or request correction | Missing note; record changed meanwhile | Status appears on the phone after sync |
| Manage accounts and assignments | Administrator | Create an account with one role; assign people to farms | Person's role does not fit | Mobile access follows current assignments |
| View and export reports | Administrator | Open Reports; print or download CSV | No data: empty state shown | Farm, crop and harvest summaries |
| Delete a record | Administrator | Confirm deletion | Dependent records exist | Record removed, or refusal explained |
