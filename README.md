# Queston Party Sync

[![CI](https://github.com/apintocr/QuestonPartySync/actions/workflows/ci.yml/badge.svg)](https://github.com/apintocr/QuestonPartySync/actions/workflows/ci.yml)
[![Release](https://github.com/apintocr/QuestonPartySync/actions/workflows/release.yml/badge.svg)](https://github.com/apintocr/QuestonPartySync/actions/workflows/release.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-emerald.svg)](LICENSE)

**Queston Party Sync** is the co-op companion addon for **Queston Forever** (World of Warcraft: Forever, `16001`). It lets a party quest together seamlessly under the party leader's plan and waypoint—with zero background overhead when solo.

## Key Features
- **Leader-Driven Plan & Waypoint Sync:** Push your active Queston Forever Chronicle plan (single-zone, multi-zone, dungeon, custom, or quest-log) and focused waypoint to your party with one click—or let members request an update anytime.
- **Party Quest Log Diff & One-Click Share:** See which quests in your log teammates are missing (and vice versa), complete with chain prerequisite hints, one-click **Share** / **Share All**, **Ask** pings, and **Locate** waypoints.
- **Party Chain Lookup & Pre-Quest Catch-Up Sync:** Detects both out-of-sync chains (where a teammate is ahead) and pre-quest chains that **everyone** in the party is missing, with one-click **Sync Plan** (layers a catch-up focus plan + pickup waypoints across the party) and **Waypoints** (multi-stop pre-quest pickup route).
- **Queston Tracker Row Badges:** Adds crisp share and waiting badges directly onto Queston Forever tracker rows via `QuestonForever.API:RegisterRowDecorator`.
- **Party Hold-Up & All-Ready Alerts:** Know immediately when you finish a quest while a teammate is still working (`5/8`) or when the entire party is ready to turn in.
- **Party Presence & Combat Deferral:** Live `X/Y Synced` status per teammate; if someone is in combat when a plan arrives, it queues safely and applies automatically on `PLAYER_REGEN_ENABLED`.
- **Opt-In Milestone Auto-Sync:** Disabled by default to avoid spam; optionally auto-syncs only on member join, leader change, or stop milestone changes.
- **On-Demand Solo Dormancy:** Background listeners (`CHAT_MSG_ADDON`, quest log events, tracker badges) stay unregistered while solo and `PartyHub` frames are lazy-constructed on first open.
- **Controller & Keyboard Ready:** Full D-Pad / `A` / `B` / `LB` / `RB` and `Tab` / `Up` / `Down` / `Enter` / `Esc` navigation inside the Party Co-op Hub.

## Slash Commands
- `/qps` — Open Settings
- `/qps hub` — Toggle the Party Co-op Hub
- `/qps chains` — Open the Chain Sync & Pre-Quest Catch-Up tab
- `/qps sync` — Push sync (Leader) or Request sync (Member)
- `/qps plan` / `/qps waypoint` — Push only Plan or Waypoint
- `/qps shareall` — Share all pushable missing quests
- `/qps status` — Print role, presence, and last sync summary
- `/qps debug` — Toggle wire/state debug logs
- `/qps test full` — Solo loopback self-test (`test capture`, `test replay`, `test full`)

## Installation
- **WowUp (Recommended):** In WowUp, choose **Install from URL** and paste `https://github.com/apintocr/QuestonPartySync`. WowUp tracks tagged GitHub Releases (`QuestonPartySync-v*.zip` + `release.json`) automatically.
- **Manual:** Download the latest `QuestonPartySync-*.zip` from [GitHub Releases](https://github.com/apintocr/QuestonPartySync/releases) and extract it into `World of Warcraft\_forever_\Interface\AddOns\` so that `Interface\AddOns\QuestonPartySync\QuestonPartySync.toc` exists.

## Development & Releases
- Run static addon checks locally: `node tools/validate.mjs`
- Run pure-Lua protocol tests (requires Lua 5.1): `lua5.1 tests/test_protocol.lua`
- See [CONTRIBUTING.md](CONTRIBUTING.md) for the GitHub Flow branch/PR/tag release process.
