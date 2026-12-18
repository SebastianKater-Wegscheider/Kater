# Kater design requirements

These rules apply across the repository. Every new user-facing feature and every change to a screen, interaction or navigation path must follow the process below. This includes small additions to existing screens, settings, menus and error handling. Internal changes with no effect on the viewer are outside its scope.

Contributors can start with the [public design materials](CONTRIBUTING.md#design-without-the-private-prototypes). A new, independently linked FigCraft walkthrough can cover the affected task. A maintainer can complete this step for a contributor who submits a design proposal. Record the review before implementing the interface.

## 1. Design the task in FigCraft before implementing the UI

1. Read the [product principles](MANIFESTO.md), [design walkthroughs](design/README.md) and [review of builds 20–39](design/REVIEW-20-39.md). Inspect the current app. For an existing flow, capture the starting point before changing it.
2. Write down what the viewer wants to do, where they start, the primary action, the expected result and how to get back. Identify affected platforms and define observable acceptance criteria.
3. Create or update an **editable, linked FigCraft prototype** under `design/`. Use the local Apple UI kits where available and realistic fictional content. Cover the complete path on each affected platform. Include loading, progress, empty results, missing data, offline or error recovery, cancellation and destructive confirmation wherever applicable.
4. Walk the prototype in Present mode. Check every changed destination, the return path and what happens to selection, focus and progress. Fix dead ends and unclear choices before writing UI code. Record the file, starting frames and decisions in a review note under `design/`.

An existing prototype may be reused when it already covers the exact behaviour being restored. Cite and verify the relevant frames. If FigCraft or a required working file is unavailable, report the specific gap and continue independent work. Leave the affected UI pending until the design can be verified.

## 2. Implement for each Apple platform

Use native SwiftUI navigation, controls, typography, spacing, materials and accessibility behaviour. Give the primary action visual priority. Keep secondary choices discoverable and destructive actions separate. Explain any custom control in the review note.

Consider iPhone, iPad, Mac and Apple TV by default, plus CarPlay when affected. Document why a platform is excluded. Design for touch and compact widths on iPhone, resizing and sidebars on iPad, windows and keyboard navigation on Mac, and remote focus, Back and viewing distance on Apple TV.

Use the chosen app language for all interface copy, including dynamic labels, accessibility actions, errors and notifications. Maintain English and German together in `Sources/MediaPlayer/Localizable.xcstrings`. Keep provider metadata, user labels and playback language preferences independent.

## 3. Verify the running app before marking the feature complete

- Build each affected target and run the relevant regression tests. Repeat the FigCraft tasks in the [running app](docs/SIMULATORS.md), including failure, recovery and return navigation.
- Capture each changed flow and compare it side by side with its FigCraft frames and the previous UI where available. Check compact and wide layouts, long labels, realistic lists, light and dark appearance, larger Dynamic Type, increased contrast, VoiceOver order and reduced motion where applicable. Exercise keyboard and remote focus in both directions.
- Check German and English with the device language set differently from the app. Build with `SWIFT_EMIT_LOC_STRINGS=YES` and run `python3 scripts/check-localizations.py <Xcode-intermediates-directory>`. Inspect the rendered strings for clipping, mixed languages and unclear wording.
- Fix discrepancies and repeat the affected checks. When native behaviour improves the design, update the prototype and record why. For a new flow, follow the [alpha walkthrough](ALPHA.md#1-design-that-evening-in-figcraft) and record the first wrong turn observed without coaching.

**Completion requires evidence.** Link the design note from [design/README.md](design/README.md). Include the tasks, frame references, reviewable previews, native comparisons, platform and language coverage, test results, revisions and outstanding checks. Distinguish prototype, simulator, hardware and viewer observations. Report missing checks explicitly and keep the affected review open. A passing build alone cannot close it.

Keep editable `.figcraft` files and Apple libraries local. Follow the [design resource rules](design/README.md#design-sources-and-limits) for previews in Git. Use fictional data and keep private screenshots and credentials out of the repository.
