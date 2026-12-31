---
name: animate-expo
description: >-
  Physics-based spring animations, staggered choreography, gesture-driven
  micro-interactions, shared-axis screen transitions, hero transitions, haptic
  feedback, and 60/120fps reduced-motion discipline adapted for Flutter + Dart
  from Expo and Reanimated best practices. Use whenever designing or editing
  transitions, interactive controls, numeric counters, sheets, onboarding, or
  3D Bunny Mascot motion in the Monetra Flutter app.
---

# Animate Expo — Flutter Motion & Spring Physics

Translate Expo / Reanimated motion engineering into crisp, compositor-safe
**Flutter + Dart** choreography built for **Monetra** (`#0D0E12` Obsidian,
`#FFFFFF` Pure White, `#2563EB` Electric Cobalt Blue, and the **3D Bunny Mascot**).

Motion must clarify spatial hierarchy, state change, or tactile confirmation—never
run decorative idle loops or make users wait through slow page entrances.

---

## 1. Expo / Reanimated -> Flutter Physics Mapping

| Expo / Reanimated Pattern | Idiomatic Flutter + Dart Equivalent | When to Use |
|---|---|---|
| `withSpring(val, { damping, stiffness, mass })` | `SpringDescription(mass: m, stiffness: k, damping: c)` + `SpringSimulation` via `AnimationController.unbounded().animateWith(...)` | Gesture release, draggable sheets, FAB expand, tactile snaps |
| `withTiming(val, { duration, easing: Easing.out(Easing.cubic) })` | `CurvedAnimation(parent: controller, curve: Cubic(0.16, 1.0, 0.3, 1.0))` | Routine UI state changes, tab switches, mode toggles (`180–300ms`) |
| `FadeInDown.delay(i * 40).springify()` | `StaggeredSlideFade` / `Interval` choreography capped at `maxDelay <= 360ms` | Above-the-fold list/ledger initial mount only |
| `Gesture.Tap()` + press scale | `SpringTapScale` (`pressedScale: 0.965`, `HapticFeedback`) or `Listener` + `Transform.scale` | Cards, ledger rows, action chips, CTA buttons |
| `sharedTransitionTag` (Expo Router) | `Hero(tag: ..., createRectTween: MaterialRectCenterArcTween.new, flightShuttleBuilder: ...)` | 3D Bunny Mascot, brand mark, balance header continuity |
| Expo Router Stack Slide + Fade | `SmoothPageRoute` / `PageRouteBuilder` with asymmetric enter (`300ms`) & faster exit (`240ms`) | Drill-in flows, sheet/full-screen routes |
| `Haptics.selectionAsync()` / `impactAsync()` | `HapticFeedback.selectionClick()`, `lightImpact()`, `mediumImpact()` | Mode switches, split presets, save confirmation |

### Calibrated Flutter Spring Presets

```dart
import 'package:flutter/physics.dart';

/// Snappy tactile press/snap (no sloppy wobble)
const monetraSnappySpring = SpringDescription(mass: 1.0, stiffness: 420, damping: 28);

/// Sheet / drawer detent settle (near-critical damping)
const monetraDetentSpring = SpringDescription(mass: 1.0, stiffness: 320, damping: 30);

/// Controlled organic delight for the 3D Bunny Mascot & celebration bursts
const monetraBunnySpring = SpringDescription(mass: 0.9, stiffness: 260, damping: 18);
```

---

## 2. Choreography & Timing Discipline

- **Exit Faster Than Entrance:** Entrances settle cleanly (`240–340ms` with `Cubic(0.16, 1.0, 0.3, 1.0)` or `Curves.easeOutCubic`); exits clear the stage rapidly (`150–220ms` with `Curves.easeInCubic`).
- **Stagger Budget Cap:** Stagger only visible above-the-fold items (`stepDelay: 35–45ms`, capped total delay `<= 280–360ms`). Never stagger recycled list items scrolled in later.
- **Shared-Axis Continuity:**
  - Horizontal (`AxisDirection.left`/`right`) for sibling step progression (onboarding slides, multi-step split flows).
  - Vertical (`AxisDirection.up`) for contextual drill-in / quick-entry sheets (`SmoothPageRoute`).
- **Hero Flight Safety:** Pair `Hero` tags (`'brand_logo_hero'`, mascot/balance anchors) with `MaterialRectCenterArcTween` and bounded `flightShuttleBuilder` so text never overflows mid-flight.
- **Haptic Thresholds:**
  - `HapticFeedback.selectionClick()` on segmented mode switches (`Personal` / `Split`) and filter chips.
  - `HapticFeedback.lightImpact()` on button release / FAB expansion.
  - `HapticFeedback.mediumImpact()` on expense saved / settlement confirmation.

---

## 3. Monetra Visual Target & Numeric Motion

- **Palette-Driven Motion:**
  - Selection indicators and active borders glide crisply in **Electric Cobalt Blue (`#2563EB`)** against **Obsidian (`#0D0E12` / `#151821`)** or **Pure White (`#FFFFFF` / `#F5F7FA`)**.
  - Avoid muddy full-screen `BackdropFilter` blurs inside fast-scrolling lists; isolate blur strictly to bounded overlays.
- **3D Bunny Mascot Choreography:**
  - Give the 3D Bunny Mascot (`assets/images/`) one authored arrival (subtle scale `0.94 -> 1.0` + `10dp` vertical settle) or interactive tap acknowledgement—never run perpetual CPU-draining idle bounce loops.
- **Kinetic Tabular Numerals:** All animated counters (`AnimatedCounterText`) and rupee (`₹`) readouts **must** declare `FontFeature.tabularFigures()` (`tnum`) so rapidly ticking digits never wobble horizontally:

```dart
import 'dart:ui' show FontFeature;
import 'package:material_ui/material_ui.dart';

Text(
  formattedAmount,
  style: textStyle.copyWith(
    fontFeatures: const [FontFeature.tabularFigures()],
  ),
)
```

---

## 4. 60/120fps Performance & Reduced-Motion Rules (Non-Negotiable)

1. **Package Import Rule:** Always import `package:material_ui/material_ui.dart` for Material widgets, route transitions, and theme tokens (and `package:flutter/physics.dart` / `package:flutter/services.dart` only for `SpringDescription` and `HapticFeedback`). Reuse existing repo primitives in `lib/widgets/motion_primitives.dart` (`AnimatedCounterText`, `SpringTapScale`, `StaggeredSlideFade`, `SmoothPageRoute`, `ShimmerBox`, `AnimatedSuccessOverlay`, `AnimatedExpandableFab`) before introducing new wrappers.
2. **Mandatory Reduced-Motion Gate:** Every animated widget and route **must** inspect `MediaQuery.disableAnimationsOf(context)`:
   - When `true`, collapse spatial translation, scale overshoot, and spring physics to `Duration.zero` (or a brief `<= 100ms` opacity fade where state feedback matters).
   - Never leave a widget stuck at `opacity: 0` when animations are disabled.
3. **Compositor-Only Frame Updates:** Animate `Transform.translate`, `Transform.scale`, `Opacity`, `ClipRRect`, or isolated `CustomPaint` wrapped in `RepaintBoundary`—never trigger full-tree `setState` on every animation tick.
4. **Resource Hygiene:** Always `dispose()` every `AnimationController`, `CurvedAnimation`, and cancel every `Timer` in `State.dispose()`.
5. **Real Interactivity & Testing:** Interactive springs/gestures must trigger real state transitions (no ornamental bounce-only buttons) and pass `flutter analyze` plus `WidgetTester` verification (`pump()` / `pumpAndSettle()`).

---

## 5. User-Mandated Craft & Micro-Interaction Rules (Fitts / Hicks / Doherty + Tactile Physics)

1. **Gliding Tab Indicator:** Every pill segment & dock uses a true continuously sliding indicator (`AnimatedPositioned` / `AnimatedAlign` / `LayoutBuilder`) — never discrete blinking backgrounds.
2. **Start Popovers at 0.95 (Never 0.0):** Menus, speed-dials ("Menu from the button"), and dropdowns open in `<= 250ms` from `scale: 0.95 -> 1.0`, fading together.
3. **No Bounce on Everyday UI:** Keep lists, dialogs, and switches critically damped; reserve organic squash-and-stretch (`monetraBunnySpring`) strictly for the 3D Bunny Mascot, toggle squash, and celebrations.
4. **Button-to-Progress & Checkmark Draw:** Primary submit CTAs morph inline into a spinner and drawn checkmark state inside the same pill geometry, keeping page layout locked (`No jumping page`).
5. **Hold-to-Delete, Swipe Actions, Delete Collapse & Animated Undo:** Destructive actions support hold-to-confirm rings or swipe-to-remove with smooth row collapse (`SafeAnimatedSize`) and an actionable Undo SnackBar.
6. **Search Unroll & Expand Same Element:** Search bars unroll smoothly from circular header buttons, and expandable detail sheets/cards expand in-place without modal clutter.
7. **Avatar Fan-Out & Carousel Depth:** Multi-friend split rows render cleanly fanned mini-avatars; onboarding/Pro carousels apply subtle depth/scale on inactive pages.
8. **Typography & Ergonomics:** Buttons stay on 1 line (`maxLines: 1`), digits use `FontFeature.tabularFigures()` ("slash the zeros" / aligned columns), respect Fitts's Law (`>= 48dp` thumb targets), Hick's Law (concise focused actions), and Doherty Threshold (`<= 280ms` tactile feedback).
