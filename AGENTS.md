# Working on the Open Opal fork

Write issues, comments, source and documentation in English. Read the [roadmap](docs/roadmap/README.md), [workflow](docs/roadmap/workflow.md), the GitHub issue, comments and linked evidence before claiming work. Use `python3 tools/plan.py` from the root for live availability. Use `python3 tools/plan.py --brief F1-01` for one handoff. The tool is read-only.

- Work on one assigned issue. Coordinate changes to the project file, signing, capture contracts, renderer and state model. Record a blocker and finish independent verification when a prerequisite is missing.
- Keep `master` aligned with upstream. Integrate fork-only work into `develop`. Start upstream changes from a clean upstream base, with one behavior and regression test per patch. Confirm the target repository before writing. Never send an upstream issue, PR or release without explicit authorization.
- Use synthetic input by default. Get explicit permission and reserve exclusive access before touching hardware. Coordinate USB, sleep and reboot with the operator outside calls. Leave the stock firmware, vendor applications, privacy database and macOS protections intact.
- Follow the [permission matrix](docs/roadmap/permissions.md). Device failures do not justify another authorization request. Do not start a camera to query its state. Keep manual pause authoritative.
- Report evidence using the [template](docs/roadmap/reports/template.md). Separate synthetic, hardware and unmeasured results. Remove media, identifiers, private paths, raw logs, credentials and signing materials before publishing. Release the hardware and restore previous settings.
