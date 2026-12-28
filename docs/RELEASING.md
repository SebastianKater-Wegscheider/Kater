# Releasing Kater

Merging to `main` completes the implementation. Store distribution is a separate decision. Get the maintainer's explicit agreement for the specific version, build, platforms and release action. Never infer approval from a milestone, a green check or Apple's approval.

## Plan a version

- Use [version milestones](https://github.com/SebastianKater-Wegscheider/Kater/milestones) for committed scope. Keep unplanned work in the backlog. Move deferred issues to the next suitable milestone before closing one.
- Use `vMAJOR.MINOR.PATCH` for stable versions. After 0.1.0, use 0.1.1 for a patch or 0.2.0 for a feature release. Increment the Apple build number independently. Record platform differences.
- Label each PR with `bug`, `regression`, `accessibility`, `enhancement`, `documentation` or `maintenance`. Add `skip-changelog` to internal work. The [release configuration](../.github/release.yml) reads labels on pull requests.
- After merge, check the linked issue. GitHub closes completed work. The [issue workflow](../.github/workflows/issue-updates.yml) records the merge and marks user-facing changes `awaiting-release`. Keep partial issues open. Remove the label if a change is reverted and reopen the issue or link a follow-up.

## Verify the candidate

1. Record platform, marketing version, build number, exact clean commit and archive for each candidate. Match them with the values in App Store Connect. Check the [release documentation](HYBRID-TESTFLIGHT.md). The [local archive check](LOCAL-APPLE-CHECKS.md) verifies unsigned AVPlayer archives. Separately verify signed hybrid archives, native libraries, debug symbols, licences, source packages, checksums and hardware results.
2. Use a build tag such as `v0.1.0-build.45` for a new candidate of 0.1.0. Preserve previously published build tags, assets and download URLs. Match each candidate to its own sources.
3. After the approved TestFlight build becomes available, add the build number, audience, platform and test steps to the relevant issues. Keep private review details and credentials out of GitHub.
4. Agree on Store submission and publication separately. Check actual availability and the live product link on each platform before announcing a release.

## Publish the verified version

- For the [first release](https://github.com/SebastianKater-Wegscheider/Kater/issues/2), confirm which builds shipped. If iOS, tvOS and macOS all ship build 44, the annotated `v0.1.0` tag belongs on `a7becee4ed26fd683215102ee8d74ca999742c3c`. Verify `git rev-parse 'v0.1.0-build.44^{commit}'` first. Preserve the [build 44 source package and checksums](https://github.com/SebastianKater-Wegscheider/Kater/releases/tag/v0.1.0-build.44). Two tags at the same commit produce an empty comparison. Write the first notes by hand.
- If platforms ship different revisions, record each build, commit, source package and availability separately. Resolve the tagging plan before publishing. Avoid implying that a change shipped everywhere.
- After explicit release approval and verification, create an annotated stable tag on the shipped commit. Push that exact tag to GitHub. Verify the tag and mirror before publishing a GitHub Release. Never move a published tag.
- For later releases, generate notes with the previous **stable** tag selected explicitly. Review the list against the shipped revision. Lead with changes people will notice. Include platform availability, known limits, Store links, source packages and checksums. Update the README and website through the usual issue and PR process once availability is verified.
- Publishing a stable GitHub Release triggers the issue workflow. It compares each pending merge commit with the tag and links the release on matching issues. Verify the run and review outstanding labels. For a retry, run **Issue updates** on `main` with the published tag. Drafts, pre-releases and build tags do not announce a stable release.

## Git mirror

GitHub owns issues, PRs, checks and releases. Run the scheduled sync on the mirror server. Copy only GitHub `main` and `v*` tags to Gitea. Use a deploy key dedicated to the destination repository. Keep board management on GitHub. Keep the mirror address and credentials private. Avoid dual push URLs on `origin`. Never mirror draft branches, force updates or propagate deletions.

Check `git ls-remote --refs origin refs/heads/main 'refs/tags/v*'` against the same command with `gitea`. If a branch diverges or a tag differs, stop and investigate before continuing. Issues, release assets and review history are separate from Git refs.
