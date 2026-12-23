# Queston Party Sync — Store & CurseForge Listing

## Short Summary (Tagline)
Co-op companion for Queston Forever: syncs leader plans & waypoints, diffs party quest logs, shares missing quests, and tracks party hold-ups—dormant when solo.

## Category
Quests & Leveling

## Target Client
World of Warcraft: Forever (`Interface: 16001`) · Requires **Queston Forever**

## Icon / Logo
`Listing/Logo-512.png` (512×512 PNG) · In-game `Media/Icon.tga` (128×128 32-bit BGRA TGA)

---

## Full Description

**Queston Party Sync** turns **Queston Forever** into a true co-op questing experience—built to be fast, spam-free, and completely dormant when you're playing solo.

### What It Does

- **Manual & Milestone Plan + Waypoint Sync**
  - **Party Leader:** Click **Sync Party** (on the minimap button or right next to Queston's **Plan** tab) to send your active Chronicle plan (single-zone, multi-zone, dungeon, or quest-log) and current waypoint/focused quest to the entire party.
  - **Party Members:** Click **Request Sync** anytime to pull the leader's current plan and waypoint.
  - **Opt-In Milestone Auto-Sync:** Off by default. Enable it in Settings if you want the leader to automatically push updates only on real milestones (a new member joining, leadership changing, or advancing to a new plan stop).

- **Party Quest Log Diff & One-Click Share (`Party Co-op Hub`)**
  - **Missing From Party:** Lists every quest in your log that one or more teammates don't have, with one-click **Share** and **Share All** buttons.
  - **Missing From Me:** Shows uncompleted quests your teammates hold that you don't have yet, with **Ask** (pings the teammate) and **Locate** (sets a waypoint to the quest's start/target).
  - **Chain Prerequisite Lookup:** Automatically reads Queston's chain data to tell you when a quest can't be shared because a teammate is missing a prerequisite quest.

- **Party Chain Lookup & Pre-Quest Catch-Up Sync (`Chain Sync` tab)**
  - **Catch-Up & Everyone-Missing Detection:** Queries party completion states (`CQ1`/`CR1`) and inspects both party quest logs and your active Chronicle plan to spot missing prerequisites—whether one teammate is behind or the entire party needs to pick up an earlier pre-quest.
  - **One-Click `Sync Plan`:** Builds a layered catch-up focus plan (`PlanShelf:Focus`) for the needed pre-quests, sets pickup waypoints, and syncs both to the party (with **End Catch-Up** to return everyone to the main plan).
  - **One-Click `Waypoints`:** Sends an ordered multi-stop pre-quest pickup waypoint queue (`WQ1`) to the party without changing anyone's active Chronicle plan.

- **Queston Tracker Row Badges**
  - Uses Queston Forever's official public `RowSlots` API (`QuestonForever.API:RegisterRowDecorator`) to place compact badges right on your quest tracker rows:
    - **Amber Share Badge:** A teammate is missing this quest — click to share immediately.
    - **Azure Wait Badge:** You've completed this quest, but a teammate is still working on it — hover to see their exact objective progress.

- **Party Hold-Up & All-Ready Alerts**
  - Optional once-per-quest chat alerts when everyone in the party is ready to turn in your focused quest, or when you've finished while a teammate is still at `5/8`.

- **Party Presence & Combat-Safe Deferral**
  - See live `X/Y Synced` status in the Co-op Hub and tooltips.
  - If a teammate is in combat when a plan update arrives, the update is queued safely and applied automatically as soon as combat ends (`PLAYER_REGEN_ENABLED`).

- **On-Demand Solo Dormancy**
  - While solo, addon message listeners, quest-log watchers, and tracker decorators stay **unregistered**, and the Co-op Hub window is **lazy-constructed** only when first opened.
  - Optional **"Dormant UI When Solo"** setting hides the minimap and Plan bar buttons outside parties.

- **Full Keyboard & Controller Support**
  - Works with mouse, keyboard (`Tab`, `Up/Down`, `Enter`, `Esc`), and WoW Forever gamepad (`LB/RB`, `D-Pad`, `A`, `B`) inside the Co-op Hub, plus bindable actions in Keybindings.

---

## Solo Testing (No Second Account Needed)
Run `/qps test full` (or `/qps test capture` → switch zones/plans → `/qps test replay`) to test the full packet chunking, server loopback, and plan/waypoint restoration solo.

## Changelog — v3.1.0
- Added **Chain Sync** tab (`Features/ChainSync.lua`) with completion queries (`CQ1`/`CR1`), everyone-missing & catch-up detection, one-click **Sync Plan** (`PlanShelf:Focus` + `WQ1` pickup waypoints), **Waypoints**, and **End Catch-Up**.
- Fixed `GetChainPrerequisites()` to read QuestonForever's `{ all, any }` prerequisite tables.

## Changelog — v3.0.0
- Added Party Quest Log Diff & One-Click Share (`Party Co-op Hub` + Chain Prerequisites).
- Added official `QuestonForever.API` tracker row badges (`Media/BadgeShare.tga`, `Media/BadgeWait.tga`).
- Added Party Hold-Up & All-Ready alerts.
- Added Party Presence (`X/Y Synced`) & Combat-Deferred Plan Apply (`PLAYER_REGEN_ENABLED`).
- Added opt-in Milestone Auto-Sync.
- Added On-Demand Solo Dormancy (`Lifecycle`) and lazy-constructed UI.
- Added custom Emerald & Gold Co-op Compass branding (`Media/Icon.tga`, `Listing/Logo-512.png`).
