# Monetra Fintech Visual Target & Flutter Implementation Contract

Applies whenever working inside the **Monetra** (`expenses`) Flutter app or any Monetra-branded fintech surface.

## 1. Visual Target: Obsidian + Pure White + Electric Cobalt Blue

- **Brand Identity:** **Monetra** featuring the **3D Bunny Mascot** (onboarding, empty ledger, AI coach, and Pro upgrade moments).
- **Primary Color System:**
  - **Obsidian Canvas (Dark Ground):** `#0D0E12` (primary background), `#151821` (elevated container), `#1C202B` (active/interactive surface), `#262B38` (hairline divider/border).
  - **Pure White Canvas (Light Ground & High-Contrast Surfaces):** `#FFFFFF` (primary light background / crisp contrast surface), `#F5F7FA` (subtle tonal group), `#E5E7EB` (hairline divider).
  - **Electric Cobalt Blue (Primary Brand & Focus Accent):** `#2563EB` (primary CTA, active segment, focus ring, selected chip/tab), `#1D4ED8` (pressed state), `#DBEAFE` / `#1E3A8A` (subtle tonal container in light/dark).
  - **Financial Semantic Colors (Accessible >= 4.5:1):** Positive owed-to-you / settled balances in high-contrast emerald (`#15803D` light / `#4ADE80` dark); negative debt / warning balances in high-contrast crimson (`#B91C1C` light / `#F87171` dark).
- **3D Bunny Mascot Discipline:**
  - Ground the 3D Bunny Mascot cleanly on `#0D0E12` or `#FFFFFF` surfaces with generous breathing room and subtle radial studio falloff.
  - Never trap the mascot inside cheap frosted-glass pills, rainbow SaaS gradients, or cluttered icon badges.
- **Anti-Slop Color Guardrails:**
  - Never use generic teal-to-purple or cyan-to-violet AI gradients (`#14B8A6` -> `#7C3AED`).
  - Never use zero-offset colored neon halos as shadows. Declare elevation once (1px hairline border OR crisp directional shadow).

## 2. Typography & Numeric Precision

- **Scale Contrast:** Sharp hierarchy between display balance numerals, compact section titles, and readable body metadata (`>= 12sp` floor for secondary copy).
- **Mandatory Tabular Figures:** Every monetary figure (`₹`, paise/rupee ledgers, split amounts, percentages, countdowns, and animated counters) **must** specify `fontFeatures: [FontFeature.tabularFigures()]` (`tnum`) so aligned ledger columns and animated numbers never jitter horizontally.
- **Dynamic Type:** Support `MediaQuery.textScalerOf(context)` without clipped labels or RenderFlex overflow.

## 3. Hard Flutter & Dart Implementation Rules

1. **Package Import Discipline:** Always import `package:material_ui/material_ui.dart` (the project's `material_ui: ^1.14.0` Material design library) for UI components and theming. Only import `package:flutter/services.dart` or `dart:ui` when specific low-level symbols (e.g., `HapticFeedback`, `FontFeature`) are needed.
2. **Reduced-Motion Compliance:** Every transition, spring scale, stagger, shimmer, and counter roll **must** inspect `MediaQuery.disableAnimationsOf(context)` and collapse spatial movement/springs to `Duration.zero` or a minimal opacity crossfade while keeping state transitions clear.
3. **Real Interactivity Only:** Every button, filter chip, split toggle, quick-entry trigger, and mascot action must execute real navigation, state mutation, or validated callback behavior—zero dead stubs, placeholder toasts, or "Coming soon" controls.
4. **Touch Targets & Semantics:** Maintain `>= 48x48 dp` Android / `>= 44x44 pt` iOS hit targets, `Semantics` labels on icon-only controls, `PopScope` for back navigation safety, and `SafeArea` awareness.
5. **Verification:** Run `flutter analyze` and relevant `flutter test` suites after UI changes, and dispose every `AnimationController`, `TextEditingController`, and `StreamSubscription`.
