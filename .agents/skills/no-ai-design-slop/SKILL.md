---
name: no-ai-design-slop
description: >-
  Anti-AI-slop design manifesto and hard UI enforcement rules eliminating
  generic rounded card stacks, teal/purple gradients, fake filler copy,
  uniform spacing, decorative icon tiles, and lifeless layouts. Use before
  designing, building, refactoring, or reviewing any screen, widget, onboarding
  flow, paywall, or ledger UI—especially for the Monetra Flutter app.
---

# No AI Design Slop — Hard UI Rules

Eliminate generic "AI-generated SaaS" defaults before a single widget ships.
Every surface must read like an intentional, high-trust fintech product crafted
for **Monetra** and its **3D Bunny Mascot**—never a recycled template.

---

## 1. Hard Banned AI-Slop Tells (Zero Tolerance)

| Banned Pattern | Why It Fails | Required Replacement |
|---|---|---|
| **Nested / stacked rounded cards** | Cards inside cards with identical `16dp` radii flatten hierarchy into uniform clutter. | Use tonal surface steps, full-bleed hairline dividers (`1px`), and deliberate typographic hierarchy. |
| **Teal / purple / aurora gradients** | Generic `#14B8A6 -> #7C3AED` meshes scream template boilerplate. | Lock strictly to **Obsidian (`#0D0E12`)**, **Pure White (`#FFFFFF`)**, and **Electric Cobalt Blue (`#2563EB`)**. |
| **Zero-offset neon glow shadows** | Colored halo blurs around buttons/cards look dated and muddy contrast. | Declare elevation once: either a `1px` crisp hairline border OR a directional offset shadow—never both. |
| **Fake filler & AI buzzword copy** | Phrases like *"Smart AI Insights"*, *"Unlock your financial future"*, *"Seamless synergy"*, or dummy names destroy trust. | Name real actions and real ledger truth (`Split equally`, `Settle ₹420`, `Scan receipt`). |
| **Eyebrow kickers & `01/02/03` badges** | Micro-uppercase tags above every heading and numbered feature grids add visual noise. | Lead directly with the heading or numeral; let scale and weight create hierarchy. |
| **Emoji or icon-tile grids** | Emoji (`🚀✨💰`) as UI chrome and identical rounded-square icon boxes look amateurish. | Use consistent vector icons (`Icons.*` / custom vector paths) aligned cleanly to baselines. |
| **Uniform spacing & centered boxes** | Equal `16dp` padding everywhere creates a lifeless, boxy rhythm. | Group tightly (`4–8dp`), separate sections generously (`24–32dp`), and vary spatial density purposefully. |
| **Dead chrome & mock interactivity** | Disabled/inert chips, "Coming soon" taps, or static mock toggles break user trust. | Every visible tap target must execute real state updates, navigation, filtering, or haptic feedback. |

---

## 2. Monetra Visual Target (Obsidian + Pure White + Electric Cobalt)

- **Dark Mode (Obsidian Ground):**
  - Primary canvas: `#0D0E12`
  - Elevated surface: `#151821`
  - Interactive / selected surface: `#1C202B`
  - Hairline separator / outline: `#262B38`
  - Primary ink: `#FFFFFF`; Secondary ink: `#A1A8B8` (>= 4.5:1 contrast)
- **Light Mode (Pure White Ground):**
  - Primary canvas: `#FFFFFF`
  - Subtle tonal surface: `#F5F7FA`
  - Hairline separator / outline: `#E5E7EB`
  - Primary ink: `#0D0E12`; Secondary ink: `#4B5563` (>= 4.5:1 contrast)
- **Brand Accent (Electric Cobalt Blue):**
  - Primary CTA, active tab, selection indicator, focus border: `#2563EB`
  - Pressed state: `#1D4ED8`
  - Subtle tonal container: `#DBEAFE` (light) / `#1E3A8A` (dark, with `#FFFFFF` or `#DBEAFE` label)
- **Financial Semantic States:**
  - Positive / owed to you: High-contrast emerald (`#15803D` light / `#4ADE80` dark)
  - Negative / you owe / error: High-contrast crimson (`#B91C1C` light / `#F87171` dark)
  - Never rely on color alone—pair with signed prefixes (`+₹` / `-₹`) or crisp directional icons.
- **3D Bunny Mascot Integration:**
  - Reserve the 3D Bunny Mascot (`assets/images/`) for meaningful narrative moments: onboarding, empty ledger state, AI coach guidance, and Pro upgrade moments.
  - Place the mascot directly on `#0D0E12` or `#FFFFFF` surfaces with clear breathing room—never inside generic frosted glass cards or rainbow halo containers.

---

## 3. Typography & Numeric Discipline

- **Clear Typographic Hierarchy:** Strong jump between hero balance display (`32–40sp`, tight tracking floored at `-0.03em`), concise section titles (`16–20sp`), and calm ledger body/metadata (`12–14sp`, never below `12sp` for readable copy).
- **Mandatory Tabular Numerals (`tnum`):** Every rupee/paise balance, transaction amount, split percentage, and animated counter **must** enable `FontFeature.tabularFigures()` so digits stay vertically aligned across rows and never shift horizontally during updates:

```dart
import 'dart:ui' show FontFeature;
import 'package:material_ui/material_ui.dart';

Text(
  formattedAmount,
  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
    fontFeatures: const [FontFeature.tabularFigures()],
  ),
)
```

---

## 4. Hard Flutter & Dart Implementation Rules

1. **Package Import Rule:** Always import `package:material_ui/material_ui.dart` for Material widgets, themes, and components (`material_ui: ^1.14.0`). Import `dart:ui` or `package:flutter/services.dart` only for low-level primitives (`FontFeature`, `HapticFeedback`).
2. **Reduced-Motion Compliance:** Always check `MediaQuery.disableAnimationsOf(context)`. When enabled, suppress slides, bounces, and spring overshoots while keeping instant or minimal crossfade state transitions clear.
3. **Dynamic Text & Overflow Safety:** Use `MediaQuery.textScalerOf(context)` and flexible layouts (`Expanded`, `Flexible`, `Wrap`, scrollable containers) so enlarged system fonts never clip or trigger `RenderFlex` overflow.
4. **Touch Targets & Accessibility:** Enforce `>= 48x48 dp` (Android) / `>= 44x44 pt` (iOS) interactive targets, `Semantics` labels on icon-only controls, `ExcludeSemantics` where decorative visuals double-speak, and `PopScope` for safe back navigation.
5. **Real Interactivity Only:** Every chip, filter pill, ledger row, coach suggestion, and mascot button must connect to real `State`, `Navigator`, or validated service actions—zero static stubs.

---

## 5. Pre-Ship Anti-Slop Audit Gate

Run this check before calling any UI edit complete:

- [ ] Zero nested rounded card stacks, zero teal/purple gradients, zero neon glow shadows.
- [ ] Zero AI buzzword copy, zero eyebrow kickers above headings, zero emoji icons.
- [ ] Obsidian (`#0D0E12`), Pure White (`#FFFFFF`), and Electric Cobalt (`#2563EB`) tokens applied consistently across both light and dark modes with >= 4.5:1 text contrast.
- [ ] All currency/split/delta values use `FontFeature.tabularFigures()`.
- [ ] `package:material_ui/material_ui.dart` used; `MediaQuery.disableAnimationsOf(context)` respected; every interactive element performs real behavior.
- [ ] `flutter analyze` passes with zero issues and relevant `flutter test` widget tests pass.
