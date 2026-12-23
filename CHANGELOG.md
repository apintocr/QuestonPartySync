# Changelog

All notable changes to **Queston Party Sync** are documented in this file.

## [3.1.0] - 2026-12-21
### Added
- **Chain Sync** tab (`Features/ChainSync.lua`) with party completion queries (`CQ1`/`CR1`), catch-up detection, and everyone-missing pre-quest detection.
- One-click **Sync Plan** (layers a catch-up focus plan via `PlanShelf:Focus` + pickup waypoints) with **End Catch-Up** to return the party to the main plan.
- One-click **Waypoints** (`WQ1` multi-stop pre-quest pickup waypoint queue, capped at 8 stops).

### Fixed
- Fixed `GetChainPrerequisites()` in `Adapters/QuestonAdapter.lua` to read Queston Forever's `{ all, any }` prerequisite tables.

## [3.0.0] - 2026-12-21
### Added
- **Party Co-op Hub** (`UI/PartyHub.lua`) with Party Status, Missing From Party, and Missing From Me views plus full keyboard and gamepad navigation.
- Party Quest Log Diff & one-click **Share** / **Share All**, **Ask** pings, **Locate** waypoints, and chain prerequisite hints (`Features/QuestDiff.lua`).
- Official `QuestonForever.API:RegisterRowDecorator` tracker row badges (`UI/RowBadges.lua`, `Media/BadgeShare.tga`, `Media/BadgeWait.tga`).
- Party **Hold-Up** & **All-Ready** alerts (`Features/HoldUp.lua`).
- Live Party **Presence** (`X/Y Synced`) and combat-safe plan deferral on `PLAYER_REGEN_ENABLED` (`Features/Presence.lua`, `Features/CombatQueue.lua`).
- Opt-in **Milestone Auto-Sync** (`Features/AutoSync.lua`).
- On-demand **Solo Dormancy** (`Lib/Lifecycle.lua`) and lazy-constructed hub UI.
- Custom Emerald & Gold Co-op Compass branding (`Media/Icon.tga`, `Listing/Logo-512.png`).

## [2.0.0] - 2026-12-20
### Added
- Initial leader-driven Queston Forever plan & waypoint sync (`Features/ManualSync.lua`).
- Chunked wire protocol (`Lib/Protocol.lua`) and `C_ChatInfo` transport (`Lib/Transport.lua`).
- Minimap button (`UI/Minimap.lua`), Plan bar hook (`UI/QuestonHook.lua`), Settings (`UI/Settings.lua`), and solo loopback test harness (`/qps test full`).
