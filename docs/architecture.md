# System architecture

```mermaid
flowchart TB
    subgraph Phone["Android phone"]
        UI[Flutter screens] --> Store[Field store and sync queue]
        Store --> SQLite[(SQLite, per account)]
        Store --> Vault[Secure storage: token]
        GPS[GPS and camera] --> UI
    end
    Browser["Administrator's browser"]
    Tunnel[HTTPS tunnel]
    subgraph Server["Local server"]
        API[DRF API] --> Models[Django models]
        Web[Django web workspace] --> Models
        Models --> PG[(PostgreSQL)]
        Models --> Media[(Photo files)]
    end
    Store -->|bearer token, HTTPS| Tunnel --> API
    Browser -->|session and CSRF| Web
```

| Part | Code | Responsibility |
| --- | --- | --- |
| Mobile screens | `mobile_app/lib/main.dart`, `forms.dart`, `detail.dart`, `sign_in.dart` | Role-appropriate screens and forms |
| Mobile data | `mobile_app/lib/field_store.dart` | SQLite, queue, API calls, conflicts |
| API | `web/field/api.py`, `activities.py`, `auth.py` | Validation, permissions, sync acknowledgments |
| API description | `web/field/openapi.py` | OpenAPI and Swagger UI |
| Web workspace | `web/field/review.py`, `reports.py`, `admin.py` | Review, reports, accounts and records |
| Data | `web/field/models.py`, `migrations/` | Tables and constraints |

## Synchronization

```mermaid
sequenceDiagram
    participant F as Flutter
    participant A as DRF
    participant P as PostgreSQL
    F->>F: Save change and change ID in SQLite
    F->>A: GET sync/scope
    A-->>F: Authorized farm IDs
    F->>A: Write with change_id and base_version
    alt change_id already recorded
        A-->>F: Original acknowledgment
    else version matches
        A->>P: Record and receipt in one transaction
        A-->>F: Saved version
    else version is stale
        A-->>F: 409 with the current record
    end
    F->>F: Remove acknowledged change, or keep it and show the conflict
    F->>A: Refresh records and review results
```

Farm writes do not use change IDs: registration is identified by the farm's UUID.

## Security

- Roles and farm assignments are checked on the server for every request. Observations and activities can be edited only by their author.
- Tokens are random, expire after seven days, are stored on the server only as SHA-256 digests, and are revoked at sign-out.
- The web workspace uses Django sessions, password validation and CSRF protection. Photos are served only after an access check.
- Secrets are read from `.env`, which Git ignores.
