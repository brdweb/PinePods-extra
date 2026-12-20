# Where the fork differs from upstream

State on 2026-12-20, after the 0.9.3 sync (`sync/upstream-2026-12-20`). Upstream is [madeofpendletonwool/PinePods](https://github.com/madeofpendletonwool/PinePods) `main` at f36caf98 (2026-12-18, release 0.9.3), and the fork contains all of it. This file is fork-only: leave it out of upstream pull requests, like `AGENTS.md`.

Refresh it after each upstream sync, and whenever an upstream pull request from the fork is merged, closed or replaced.

## Upstream pull requests from the fork

| Upstream PR | Fork source | State | Notes |
|---|---|---|---|
| [#1114](https://github.com/madeofpendletonwool/PinePods/pull/1114) auto-queue (#648) | fork #43, #45, #46 | Merged 2026-11-27 as migration **119** | The fork now uses upstream's 119. Nothing left to reconcile. |
| [#1160](https://github.com/madeofpendletonwool/PinePods/pull/1160) Music Assistant (#1014) | branch `upstream/music-assistant-1014` | Opened 2026-11-25 as a draft. On 2026-12-03 it was rebased onto upstream 827b92a8, moved to migration **120** (upstream gave 119 to auto-queue) and marked ready for review. | Same bridge as the fork, including the #55 and #61 fixes, without alternate enclosures. It has no mobile UI, native provider or fork-only extras (see below). On 2026-12-20 it is still open, with no maintainer review or comment, and it now conflicts: upstream 0.9.3 used migrations 120-124 (AI transcription backend, AI auto defaults, gpodder PinePods feeds, trusted networks, OIDC subject), so its migration must move to **125**. Its branch is based on 827b92a8, before demo mode (#1202) and before the URL guard's `guarded_client()`, so its Music Assistant routes are not in upstream's demo guard. |
| [#1189](https://github.com/madeofpendletonwool/PinePods/pull/1189) page tests wait for text | fork #71 | Merged 2026-12-05 | Sync #72 brought it back with no change to `web/src/tests/pages.rs`. Nothing left to reconcile. |

## Upstream pull requests carried in the fork before upstream merges them

Upstream merged #1182 (Modernize web dialogs) on 2026-12-03 with the same commit the fork had carried since #68, so it no longer differs. Fork dialogs built on its `Modal`: `chapter_list.rs`, and the Music Assistant transcript and sleep-timer dialogs.

| Upstream PR | Fork PR | Upstream state | On the next sync |
|---|---|---|---|
| [#1108](https://github.com/madeofpendletonwool/PinePods/pull/1108) trusted internal feed hosts | #49 (cherry-pick), **replaced** at the 0.9.3 sync | Still open, third-party. Superseded by upstream's own Trusted networks (Settings → Admin, migration 123, #1220). | The 0.9.3 sync took upstream's `url_guard.rs` and dropped the cherry-pick. `PINEPODS_FEED_ALLOWED_HOSTS` / `_CIDRS` still work: `ENV_TRUST` in `url_guard.rs` adds them to the trusted entries, read like admin entries, so only private, shared, loopback and unique-local addresses can be trusted. The README and the Music Assistant live rig use them. Nothing left to reconcile if upstream closes #1108. |
| [#1057](https://github.com/madeofpendletonwool/PinePods/pull/1057) listen address, unix sockets, systemd | #50 (cherry-pick) | Open, third-party. Mergeable; no commit since 2026-11-13. | Same as #1108. Touches `rust-api/src/listener.rs`, `systemd.rs`, `config.rs` and `main.rs`. |

## Fork-only features (not offered upstream yet)

- **Music Assistant.** Server bridge (`rust-api/src/services/music_assistant.rs`, `handlers/music_assistant.rs`), web speaker player and settings, mobile speakers in Other devices (#65), native-provider playback for matching accounts (#64, with the out-of-tree provider [brdweb/ma-provider-pinepods](https://github.com/brdweb/ma-provider-pinepods)), sleep timer, next episode, chapters, transcript follow, and the live test rig (`rust-api/tests/live/music-assistant/`). Migration **901**. #1160 covers the bridge and web UI. It has no alternate-enclosure choice, transcript follow, chapter art, native provider (#64) or mobile speakers (#65).
- **Podcasting 2.0.** The full namespace parse and API (`docs/podcasting2-api.md`), alternate enclosures, live items, podroll, Podping refresh, and chapter and transcript extras on web and mobile. Migration **900**.
- **Value4Value.** Boosts, streaming sats and remote value splits (`docs/value4value.md`). Migration **902**.
- **Fixes that upstream also needs.**
  - #66: versioned web modules (`startup/version-web-bundle.sh`, nginx caching). Without it, an upgraded server can serve a blank page because of SRI failures in cached browsers.
  - #37: FallbackImage retries the image proxy after `src` changes.
  - Both are small and independent. Check that upstream hasn't fixed them before sending. On 2026-12-20 (0.9.3) upstream still has no `startup/version-web-bundle.sh`.
- **Known gap: demo mode.** Upstream's demo guard (#1202, `DEMO_MODE=true`, off by default) is a list of blocked routes. It doesn't list the fork's Music Assistant routes (`music_assistant/settings`, `music_assistant/test`, `music_assistant/command`), which reach a server the user names. Add them before running the fork as a demo, and to #1160 or its successors when they are rebased.
- **Fork tooling.** `AGENTS.md`, `CLAUDE.md`, `docs/agent-mistakes.md`, this file, the Android side-by-side test APK workflow, CI skips for iOS and GitHub Pages, and the startup script tests.

## Fork adjustments made at the 0.9.3 sync

- `tokio-tungstenite` moved to 0.30 (upstream's dev dependency), so the Music Assistant client and the tests share one version.
- Value4Value lookups use upstream's `url_guard::guarded_client()` (connect-time DNS check) instead of the removed public `guarded_redirect_policy`.
- The alternate-enclosure download loops (`handlers/episodes.rs`, `services/tasks.rs`) use `guarded_client()`, guard every source, and send feed credentials only to the original enclosure on the feed's own site (`feed_credentials_for`). When the guard refused the last source, the episode download handler answers 400, as upstream's `client_download_refuses_an_internal_enclosure` expects.
- Flutter is 3.50.3 (upstream), also in the fork-only `android-test-apk.yml`.

## Database migrations

- Fork migrations are 900-902. `RENUMBERED_MIGRATIONS` in `database_functions/migrations.py` maps the fork's old 063-065 onto them.
- Upstream's highest migration is 124 (0.9.3); 117 is unused. Grep every `register_migration` number before picking a new one, because file order is not numeric order.
- **If upstream merges Music Assistant under its own number N** (#1160 or a successor), stop registering fork migration 901. Add `"901": ("music_assistant_settings", "N")` to `RENUMBERED_MIGRATIONS` so fork databases record it under upstream's number. First check that upstream's table matches 901, and add any missing columns in a new fork migration.

## Plan for upstream Music Assistant

### Step 1 (done 2026-12-03): make #1160 reviewable

#1160 was rebased onto upstream `main` (827b92a8, after #1182) and moved to migration 120. Its chapter list and Music Assistant dialogs now use upstream's `Modal`, with the SQLite baseline regenerated. Its description now settles the design question the fork's way: speakers stay in `ma_devices`, and clients opt in, as the fork does in #65. The mobile speaker list is offered as a follow-up. It was then marked ready for review, with a note in #1014. The clock for step 2 starts on that date.

### Step 2: if #1160 gets no maintainer response by 2026-12-17 (14 days after it was marked ready)

The deadline has passed. On 2026-12-20 #1160 still has no response, while the maintainer was active again and released 0.9.3 on 2026-12-18 without touching it. Step 2 is due; it waits for the maintainer's go-ahead. #1160 now conflicts and needs migration 125 (see above), so the split in 2.2 starts from a rebase either way.

The maintainer merges their own PRs within a day or two, but outside work has waited: #1114 took 15 days, and #1108 and #1057 have been open for weeks. Reduce what upstream has to review:

1. **Send the small API change first, on its own.** #64 adds two server changes:
   - a `music_assistant` listen client in `rust-api/src/database/progress.rs`;
   - `progress_updated_at` (when the saved position was recorded) in `get_episode_metadata` in `rust-api/src/database/episodes.rs`, for Postgres and MySQL.

   Together they're about ten lines plus a test, and generic. With them, stock PinePods works with the out-of-tree [Music Assistant provider](https://github.com/brdweb/ma-provider-pinepods), and Music Assistant users get native PinePods playback and speed without upstream carrying the bridge. Re-check the provider against stock upstream before sending.
2. **Split the bridge.** Close #1160 with a comment pointing to:
   - (a) the server bridge, settings API and migration 120, with no UI;
   - (b) the web speaker controls and settings page, stacked on (a).

   Each is reviewable alone.
3. Send #66 (versioned web modules) and #37 (FallbackImage retry) as separate bug-fix PRs at any time. They don't depend on Music Assistant and they shrink the fork's diff.

### Step 3: if the split PRs also stall, about 30 days after step 2, or the maintainer declines the bridge

- Keep the bridge fork-only for good and rely on the provider route (step 2.1) for upstream users.
- Keep fork Music Assistant code in its own files, and keep hooks into shared files (`audio.rs`, `remote_devices.rs`, `episode_layout.rs`, `styles.css`) as small as possible, so syncs stay cheap.
- Don't offer Podcasting 2.0 or Value4Value upstream until Music Assistant is settled. When it is, open an issue first with the scope, then send Podcasting 2.0 in parts: parse and API, then web, then mobile.

## Plan for the mobile Music Assistant work

Mobile only talks to the bridge, so none of it can go upstream before the bridge does. It follows #1160:

- **If upstream merges the bridge** (#1160 or the split in step 2): send the mobile work as one follow-up, squashed onto upstream `main` on `upstream/music-assistant-mobile`. It holds the mobile speaker list from fork #65 and the mobile pull requests that followed it: #74 (settings page), #75 (next episode and sleep timer), #76 (resume or start over), and any later ones (groups; chapters and transcript follow). #1160's description already offers the speaker list as a follow-up. If the squash is too large to review, split it: the speaker list first, then settings and controls.
- **If upstream declines the bridge, or step 3 is reached:** the mobile work stays fork-only. Upstream users rely on the out-of-tree provider, which needs no PinePods mobile UI.

The fork reviews this work as several small pull requests. Upstream never sees that split.

## Rules for upstream pull requests

- Pass the base repository explicitly (`-R madeofpendletonwool/PinePods` for upstream, `-R brdweb/PinePods-extra` for the fork). See `docs/agent-mistakes.md`.
- Squash each feature into its own branch named `upstream/<topic>`, built from upstream `main`.
- Leave out `AGENTS.md`, `CLAUDE.md`, `docs/agent-mistakes.md`, this file, and the `.gitignore` lines for `AGENTS.local.md` and `CLAUDE.local.md`.
