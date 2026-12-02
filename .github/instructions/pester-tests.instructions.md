---
description: "Use when writing, reviewing, or debugging Pester tests for Omnicit.PIM. The conventions live in CLAUDE.md, section Testing Conventions, and in docs/development/testing.md: importing the module by name, module-scoped mocks of Initialize-OPIMAuth, Invoke-OPIMGraphRequest and Invoke-OPIMArmRequest, pipeline input objects, type-tagged output, and ShouldProcess testing. Never call live APIs in tests."
applyTo: "tests/**/*.ps1"
---

# Pester Test Conventions -- Omnicit.PIM

The conventions for this repository's tests live in [CLAUDE.md](../../CLAUDE.md), section
"Testing Conventions" (the root form and the hard rules), and in full in
[docs/development/testing.md](../../docs/development/testing.md). Read both before writing,
reviewing or changing a test; they are the single owner of those rules, and this file only points
there.

The sections "SECURITY (Hard Rules - High Privilege)" and "Error Handling" in the same file say what
a test must never do and which errors a function is expected to emit.
