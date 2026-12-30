# Working on Kater

## Required workflow for every change

This applies to code, tests, documentation, design, tooling and maintenance, including requests made in chat. GitHub is the source of truth. Use the [issue tracker](https://github.com/SebastianKater-Wegscheider/Kater/issues) and the [work board](ROADMAP.md#work-board). Keep public project records in English. Answer the person in their language.

1. **Start with the issue.** Search open and closed issues before editing. Reuse an existing issue for refinements, tests and fixes within scope. For each independent, actionable change, create a public issue automatically before implementation. Record the task, observable acceptance criteria, platforms and known limits. Questions and brainstorming alone need no ticket. Use fictional examples. Never publish private chat, personal details, server addresses, raw logs, credentials or private assets. Handle sensitive reports privately under [SECURITY.md](SECURITY.md).
2. **Plan the work.** Apply type and relevant platform or area labels. Use a version milestone only for planned work. Add new issues to the [Kater GitHub Project](https://github.com/users/SebastianKater-Wegscheider/projects/1) when creating or triaging them. Update the board directly on GitHub as work moves through Backlog, Planned, In Progress, Testing and Done. Check status after merge. Keep board management in GitHub and this workflow, with no background task on a contributor’s machine. Record blockers and missing evidence. Separate independently shippable changes.
3. **Isolate the change.** Fetch the latest GitHub `main`. Use a short-lived `codex/<issue>-<short-name>` branch. Use a separate Git worktree for concurrent work. Preserve existing local edits. Never push directly to `main`, force-push, move published tags or bypass protections. Push the topic branch to GitHub only.
4. **Design and verify.** Follow the design requirements below before implementing any visible change. Follow the [contribution checks](CONTRIBUTING.md#before-opening-a-pull-request). Review the full diff, run relevant tests and record results and gaps. Leave incomplete work open.
5. **Open a draft pull request** to `main`. Use an English title suitable for a squash commit. Put `Closes #123` on a separate line for each issue fully addressed or `Refs #123` for partial work. Use real local issue numbers. Include design evidence when applicable. Label the PR for [release notes](.github/release.yml), including `skip-changelog` for internal work.
6. **Finish routine changes autonomously.** For the requested work, mark the PR ready once verified. Resolve review threads. Verify the exact reviewed head against current `main`. Require passing `issue` and `repository` checks. Run the [trusted Apple launcher](docs/LOCAL-APPLE-CHECKS.md) for every PR. Require `swift` and `archives` to pass unless the dedicated GitHub App reports both as `skipped` for a verified documentation-only diff. Repeat after any head or base change. Squash-merge without a separate routine approval. Never merge unrelated contributions automatically. Verify the merge, topic branch cleanup, issue status and [mirror](docs/RELEASING.md#git-mirror). Report the issue, PR, checks and any remaining gaps.
7. **Separate integration from distribution.** Done means merged. Confirm the issue has a merge update and add the tested build number when it actually reaches testers. Follow the [release checklist](docs/RELEASING.md). Require separate explicit agreement for App Store releases, submissions, uploads, changes to distribution and stable release publication. A successful merge or Apple review never authorizes release. Verify actual availability before announcing it, tagging the shipped revision or changing store links.

## Personal test devices

Use [Kater Test](docs/KATER-TEST.md) exclusively for local installs and updates on personal devices. Keep **Kater** for App Store updates. Never overwrite, remove or re-sign the regular app or copy its data into the test sandbox. Build from the requested checkout with the private test configuration. Check the installed version and launch the test app. Keep device details local.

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
