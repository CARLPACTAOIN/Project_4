# Project 4: Agricultural Field Data Collection and Farm Monitoring System

**Source:** `capstone-projects-finals.pdf`, pages 1, 5–6, and 8–9. This document consolidates the selected project and all applicable shared requirements. Projects 1, 2, 3, and 5 are excluded. The requirements below are taken from the assignment brief; no additional mandatory features or implementation decisions have been introduced. The documentation requirements reflect the reduced scope later communicated by the instructor.

## 1. Project Description

An offline-capable field data collection and farm monitoring platform for farm operators and agricultural enumerators. The Flutter application captures farm registrations, crop records, activities, geographic coordinates, field photos, observations and harvest results. Field data is stored locally without an internet connection and synchronized to the Django and PostgreSQL backend when connectivity is available.

## 2. Project Objectives

1. Build a structured farm and agricultural observation database.
2. Implement offline data collection on Flutter devices.
3. Develop DRF services for secure data exchange and reliable synchronization.
4. Support GPS-referenced crop monitoring and field activity records.
5. Provide farm, crop and harvest reports for administrators.

## 3. Required Technology Stack and Minimum Implementation Standard

The project requires a functional Django-based administrative web application, REST APIs using Django REST Framework, a PostgreSQL database, and an installable Flutter Android application. The Flutter app must consume actual DRF endpoints and display persisted records. Static screens, hardcoded-only data, or an unintegrated mobile prototype do not meet the minimum standard.

| System component | Required technology |
| --- | --- |
| Backend | Python / Django |
| APIs | Django REST Framework (DRF) |
| Mobile | Flutter (Dart), Android target |
| Database | PostgreSQL; local SQLite for offline operation |
| Web administration | Django templates, HTML, CSS, JavaScript, Bootstrap/Tailwind |
| Authentication / security | Django authentication, DRF-compatible token authentication, role permissions |
| API documentation / tests | OpenAPI / Swagger; Postman or equivalent |
| Version control / distribution | Git repository, deployable server, release APK |

## 4. Required System Features

| Module | Minimum required functionality |
| --- | --- |
| User roles | Administrator, field enumerator and farm operator |
| Farm registry | Farm identifier, operator, area, location and assigned crops |
| Geolocation | Capture GPS coordinates with device permission |
| Crop records | Crop type, variety, planting date and expected harvest |
| Field observations | Condition, issues, field notes and photos |
| Activity log | Land preparation, planting, fertilization, irrigation and harvest |
| Harvest records | Date, quantity and measurement unit |
| Offline storage | SQLite-backed local capture and pending changes |
| Synchronization | Queue, upload, acknowledgment and retry after reconnection |
| Conflict handling | Duplicate prevention and explicit conflict detection/resolution |
| Data review | Administrative validation of submitted records |
| Dashboard and reports | Farm registrations, crop distribution and harvest summaries |

## 5. Flutter Mobile Application

Field enumerators register farms, capture coordinates and photos, complete forms offline, inspect pending synchronization records and synchronize when connectivity returns. Farm operators see authorized records and record field activities.

## 6. Project-Specific Required Deliverables

- [ ] Django farm administration interface with PostgreSQL
- [ ] DRF farm, crop, field activity and synchronization endpoints
- [ ] Flutter Android app with local SQLite persistence
- [ ] Synchronization and conflict-resolution functionality
- [ ] Administrative reports
- [ ] System architecture diagram, ERD, data dictionary and API endpoint documentation
- [ ] Tested offline and reconnection behavior, APK and source repository

## 7. Project-Specific Student Completion Checklist

- [ ] User role controls
- [ ] Farm and operator registration
- [ ] GPS capture with consent
- [ ] Crop details and schedules
- [ ] Field observation records
- [ ] Photographic capture and upload
- [ ] Activity logs and harvest records
- [ ] Offline SQLite persistence
- [ ] Pending sync queue and retry flow
- [ ] Duplicate prevention and conflict handling
- [ ] Server validation and administrative review
- [ ] Farm dashboard and summary reports
- [ ] Flutter field enumerator and operator screens
- [ ] Offline/reconnection/integration tests
- [ ] Deployment and demonstration

## 8. Common Technical and Documentation Requirements

These minimum requirements also apply to Project 4. Faculty evaluators should verify them using the working application, supporting documentation and tests.

### 8.1 Backend and API Checklist

- [ ] Django project organized into appropriate applications
- [ ] PostgreSQL models, relationships, constraints and repeatable migrations
- [ ] DRF endpoints for core CRUD operations and project workflows
- [ ] Server-side authentication and role/object permissions
- [ ] Serializer-based request validation and appropriate HTTP status codes
- [ ] Pagination, search/filter where applicable and consistent API errors
- [ ] OpenAPI documentation with sample requests/responses
- [ ] Tests for valid and invalid requests and permission enforcement

### 8.2 Flutter Mobile Checklist

- [ ] Flutter Android app installs and runs on a physical device or emulator
- [ ] Login/logout and protected requests authenticate against the API
- [ ] Role-appropriate screens and navigation
- [ ] Actual API data displayed; record creation/update through API requests
- [ ] Input validation and meaningful loading, empty, offline and error states
- [ ] Secure credential storage and expired-session handling
- [ ] Readable layouts across common Android screen sizes
- [ ] Release APK tested against a deployed backend

### 8.3 Documentation and Quality Assurance Checklist

- [ ] Approved project scope, problem statement and measurable objectives
- [ ] Use-case model with essential use-case descriptions
- [ ] API endpoint documentation
- [ ] System architecture diagram
- [ ] Entity Relationship Diagram (ERD)
- [ ] Data dictionary
- [ ] Backend, web and Flutter source code under Git version control
- [ ] End-to-end demonstration with representative sample records already entered in the system; populate it with as much data as possible

## 9. Final Capstone Submission Package

| Deliverable | Minimum acceptance evidence |
| --- | --- |
| Capstone manuscript | Problem, objectives, scope, design, implementation, testing and conclusions |
| Backend and web source | Django application, requirements/dependency file and configuration example |
| API implementation | Working DRF endpoints and API documentation |
| Flutter source and APK | Complete mobile source and installable Android release |
| Database | Models, migrations and extensive non-sensitive sample data |
| Design documents | Architecture, ERD, data dictionary and use cases |
| Testing | Core functionality, integration and access controls tested; no formal test-results document required |
| Deployment | Accessible backend and reliable phone-to-server connection |
| Git repository | Complete project history and README |
| Demonstration | Live complete transaction across Flutter, API, PostgreSQL and Django admin |

## 10. Evaluation Rubric

| Criterion | Weight | Evidence |
| --- | ---: | --- |
| Functional Completeness | 25% | Required functional features and workflows operate correctly. |
| Backend and API Implementation | 20% | Data models, API quality, authentication and authorization. |
| Flutter Mobile Application | 20% | Mobile usability, real integration and error handling. |
| Database Design and Data Integrity | 10% | Sound schema, constraints, consistency and transaction handling. |
| Testing and Software Quality | 10% | Documented tests and resolved critical defects. |
| Technical Documentation | 10% | Specifications, diagrams, API references and guidance. |
| Deployment and Demonstration | 5% | Working deployment and verified end-to-end transaction. |
| **TOTAL** | **100%** | |

**Note:** The original rubric is preserved because no updated rubric has been provided. Its references to documented tests, specifications and guidance do not reinstate documentation deliverables removed from Sections 8.3 and 9.

## 11. Mandatory Acceptance Demonstration

A student must initiate a transaction using Flutter, submit it through DRF, persist the result in PostgreSQL, process or verify it through the Django web interface, and observe the updated result in Flutter. All critical functional and security checks must pass before final acceptance.

### Evaluation Record

- **Student group:** __________________________________
- **Project assigned:** Project 4 – Agricultural Field Data Collection and Farm Monitoring System
- **Evaluator:** __________________________________
- **Date:** __________________________________

## 12. Implementation Decisions Not Specified in the Brief

The source does not prescribe exact database tables, API URLs, package versions, synchronization protocol, conflict-resolution policy, offline authentication behavior, hosting provider, UI design, or development schedule. These are implementation decisions to define separately in the project's design documents. They must satisfy the mandatory requirements above.
