# Contributing & GitHub Flow Guide

**Queston Party Sync** is structured to live directly inside your World of Warcraft: Forever addon folder (`_forever_\Interface\AddOns\QuestonPartySync`) so you can test live with `/reload` and manage releases via **GitHub Flow**.

## 1. First-Time GitHub Setup

From `c:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\QuestonPartySync`:

```powershell
git add -A
git commit -m "chore: prepare QuestonPartySync for GitHub Flow"
git remote add origin https://github.com/<your-user>/QuestonPartySync.git
git push -u origin main
```

Recommended GitHub repository settings:
- **Settings → Branches → Branch protection rules** on `main`:
  - Require a pull request before merging.
  - Require status checks to pass (`validate-and-test`).

## 2. Day-to-Day GitHub Flow

1. **Create a short-lived branch** from `main`:
   ```powershell
   git switch main
   git pull origin main
   git switch -c feat/my-change
   ```
2. **Edit & test in-game (WoW: Forever):**
   - Run `/reload` in WoW Forever.
   - Run `/qps test full` to verify solo loopback plan & waypoint sync, and test UI/controller navigation if UI changed.
3. **Run local static validation:**
   ```powershell
   node tools/validate.mjs
   ```
4. **Open a Pull Request** targeting `main`. GitHub Actions (`.github/workflows/ci.yml`) automatically runs:
   - `node tools/validate.mjs` (TOC, exact-case file/media references, 32-bit TGA headers, Lua 5.1 syntax, `.pkgmeta` checks)
   - `luacheck .`
   - `lua5.1 tests/test_protocol.lua`
5. **Squash-merge** the PR into `main` once checks are green.

## 3. Tag-Driven Releases (WowUp & GitHub Releases)

1. Update `CHANGELOG.md` with the new version section (e.g., `## [3.2.0] - YYYY-MM-DD`).
2. Commit the changelog on `main`, then create and push an annotated version tag:
   ```powershell
   git tag -a v3.2.0 -m "Release v3.2.0"
   git push origin v3.2.0
   ```
   - Use `-alpha1` or `-beta1` suffixes (e.g., `v3.2.0-beta1`) for pre-releases.
3. GitHub Actions (`.github/workflows/release.yml`) validates the tag commit and runs `BigWigsMods/packager@v2` to:
   - Replace `@project-version@` in `QuestonPartySync.toc`.
   - Package runtime files into `QuestonPartySync/` inside `QuestonPartySync-v3.2.0.zip` (excluding `Listing/`, `tests/`, `tools/`, `.github/`, etc.).
   - Publish the ZIP and `release.json` to **GitHub Releases**, enabling automatic updates in **WowUp**.

## 4. Optional CurseForge & Wago Uploads

If you connect CurseForge or Wago later:
- Add `WAGO_API_TOKEN` and/or `CF_API_KEY` under **Settings → Secrets and variables → Actions** (and optionally add `## X-Curse-Project-ID:` / `## X-Wago-ID:` to `QuestonPartySync.toc`).
- **Important:** **Never** configure both CurseForge's hosted repository packaging webhook and the `CF_API_KEY` secret in `.github/workflows/release.yml` for the same repository—use **one** publishing path so tags are never uploaded twice.
