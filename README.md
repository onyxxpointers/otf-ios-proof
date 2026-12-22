# SideStore with HealthKit (unofficial build)

A modified copy of [SideStore](https://github.com/SideStore/SideStore), built for one
person's own phone. It is not made or endorsed by the SideStore team.
Modified on 2026-12-22.

This branch holds only the build workflow and the changes. The complete source of a
build is the upstream commits below, plus `patches/`, plus the workflow.

| Component | Upstream commit |
|---|---|
| SideStore (`develop`) | `452e5f97796e8feae1725e7b15f4b1b0923c8a08` |
| SideSign (submodule) | `752d1ef602aa792a432ffa1e71646dc1ecf7363c` |
| minimuxer (submodule, unchanged) | `f7799c48a95a09ec4c94a8df58b0a55e0d8bb2bb` |

Swift packages are pinned by SideStore's committed `Package.resolved`.

## Changes

- `sidesign-healthkit.patch`: an app that declares HealthKit now gets the HealthKit
  capability (`HK421J6T7P`) requested on its App ID, also on free accounts. Adds tests.
- `sidestore-healthkit.patch`: installing or refreshing stops with an explanation if
  Apple's profile does not grant HealthKit. SideStore no longer offers to "update"
  itself, which would replace this build with the unpatched one.
- `sidestore-refresh-link.patch`: opening `sidestore://refresh-all` does what the
  "Refresh All" button does. It takes no parameters.
- `sidestore-pr1809-signin.patch`: the unmerged upstream pull request
  [#1809](https://github.com/SideStore/SideStore/pull/1809) by Johnzx07, at commit
  `81d13381164e20f5a98f51abb03e07cacd604b64`, as one diff. Without it sign-in fails
  (HTTP 503, upstream issue #1745).

- `sidesign-test-import.patch` (tests only): adds the `import Foundation` that upstream's
  `SideSignTests.swift` is missing; without it the upstream tests do not compile.

## Reading the CI results

Runs finish "successful" even when something fails, to avoid failure emails. Ignore the
tick. Look at the run's summary, or the artifact name: only
`SideStore-otf-tests-passed` has passed every test and check.

## Licence

SideStore is licensed under the GNU Affero General Public License v3.0 (`LICENSE`),
and these changes are offered under the same licence.

## Not tested

No step of this has been tried against a real Apple ID or a real phone.
