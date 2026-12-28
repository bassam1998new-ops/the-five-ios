# The Five — iOS

Native **Swift & SwiftUI** iOS application for **The Five** — a modular multi-product suite starting with **Five HR** and expanding to **Workplace**, **Finance**, and future products inside one lightweight shell.

> **Launch Strategy:** Build **Five HR** completely inside **The Five** shell first, integrate **Workplace** once its APIs and specs stabilize, and submit to the App Store as **The Five** with zero placeholder ("Coming Soon") tabs.

---

## Core Engineering Principles

1. **Native & Lightweight:** Swift + SwiftUI with Apple-first frameworks (`URLSession`, `Observation`, `PDFKit`, `AVFoundation`, `CoreLocation`, Keychain) and minimal third-party dependencies.
2. **Modular Swift Packages:** Clean separation between `AppShell`, `Core*`, `DesignSystem`, and independent `Feature*` packages (`FeatureHR`, `FeatureWorkplace`, `FeatureFinance`) with **zero direct imports between product modules**.
3. **Standalone OR Linked Products:** Every product works standalone or linked with sibling products. The Product Switcher is automatically hidden when an org owns only one product.
4. **Capability-Driven Permissions:** Never hardcode role names (`owner`, `hr`, `manager`). Drive all UI visibility and actions from server-issued flat capabilities (`session.can("hr.leave.approve")`) so org owners can customize roles without breaking iOS.
5. **Generated API Contract:** Never hand-write API paths or DTOs. Generate the Swift client directly from the shared OpenAPI 3.1 contract via `swift-openapi-generator`.
6. **Bilingual & Accessible from Day 1:** Full English & Arabic (RTL mirroring, keeping digits `0–9`), VoiceOver labels, and Dynamic Type built into every `DesignSystem` component.

---

## Branching & Workflow

- **`main`** — The single iOS development and integration branch. Every feature and bugfix targets a ready, reviewed PR to `main`; never push directly.
- **`staging`** — Retained historical iOS branch, not a development target. Private hosted staging verification and owner-approved signed distribution remain separate gates; merging to `main` is not an App Store release.

---

## Start here

Start a reviewed feature branch from `main`. [What is actually built and what to do next](docs/ROADMAP.md#takeover-checkpoint) distinguishes the app shell from working employee flows. [Development and proof](docs/DEFINITION-OF-DONE.md#where-to-run-what) explains how to work from a PC without renting a Mac.

## Documentation

- [Roadmap (Sprint 0 → Sprint 8)](docs/ROADMAP.md)
- [Architecture & Design System](docs/ARCHITECTURE.md)
- [Five HR: how it works and what it needs](docs/HR-APP.md)
- [What the app is missing compared with the website](docs/WEB-PARITY.md)
- [Cross-Team Handoffs (HR/Backend, Android, Owner/Legal)](docs/TEAM-HANDOFFS.md)
- [Definition of Done](docs/DEFINITION-OF-DONE.md)
- [Public Repository Hygiene](docs/PUBLIC-REPO-HYGIENE.md)
- [Engineering Guardrails (AGENTS.md)](AGENTS.md)
