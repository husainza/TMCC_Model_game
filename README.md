# CAR-T (TMCC Model Game)

Educational CAR-T / LNP / TMCC battle simulation.

| Path | Role |
|---|---|
| [`index.html`](index.html) | **Mechanics reference only** (HTML5 prototype). Do not wrap in WebView. |
| [`Native/`](Native/) | **Shipping app** — SwiftUI shell + Metal renderer + Swift simulation |

## Native app (iPhone, iPad, Mac)

Display name **CAR-T**. Bundle ID: `com.husainza.CART`. Development Team: `CRWGC6URDR` (set in the Xcode project). App Store Connect listing name **Celpreso** is ASC-only — Xcode target stays **CART**.

### Open in Xcode (Mac required)

1. Clone this repo on a Mac with **Xcode 15+** (iOS 17 / macOS 14 SDKs).
2. Open **`Native/CART.xcodeproj`**.
3. Select the **CART** scheme.
4. Pick a destination: iPhone Simulator, iPad Simulator, or My Mac.
5. Signing should already use team `CRWGC6URDR` and bundle ID `com.husainza.CART`.
6. Run (⌘R). You should see a Metal clear/tint backdrop and a Deploy stub HUD.

### Package layout

```
Native/
  CART.xcodeproj          # Multiplatform app (iOS + iPadOS + macOS)
  CART/                   # SwiftUI app target (shell, input, session)
  Packages/
    TMCCSim/              # Pure Swift rules (dose, TMCC, phases) — unit-testable
    TMCCMetal/            # MTKView host + Metal clear pass + shaders
```

- **TMCCSim** — CPU simulation; port mechanics from `index.html` here (not presentation).
- **TMCCMetal** — custom Metal 2D/particle renderer (scaffold draws a full-screen tint pass).
- **CART** — SwiftUI menus/HUD, Game Controller + Mac keyboard hooks, wires sim ↔ Metal.

### Input stubs (v1 hooks)

| Platform | Deploy | Pause |
|---|---|---|
| Mac keyboard | Space | P |
| Game Controller | A / buttonA | Menu |
| Touch | HUD **Deploy LNP** button | (later) |

### What still needs a Mac / Xcode

This Linux CI/cloud environment **cannot**:

- Compile Metal shaders or run the GPU path
- Launch iOS/iPad Simulator or a Mac `.app`
- Assign signing, archive, or upload TestFlight / App Store builds

Do those steps locally (or via Xcode Cloud / a Mac runner) after opening the project above.

## Prototype

Open `index.html` in a browser only to review educational mechanics (LNP → CAR-T → TMCC → B-cell repopulation). Shipping visuals and UX are native redesigns.
