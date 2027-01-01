# Store and releases

Everything the CurseForge page and a release are made of. What is the source and what is made from it:

| File | What it is |
|---|---|
| [project.json](project.json) | name, one-line summary, categories, links: the fields of the CurseForge form; description and topics of the GitHub page |
| [curseforge.md](curseforge.md) | the page's description: paste it (Markdown mode) |
| [logo/mark.svg](logo/mark.svg) | the logo. Everything else in `logo/` and `art/*.png` is made from it |
| [logo/concepts/](logo/concepts/) | the three ideas: `a` Interlock (in use), `b` Broken tile, `c` Four shards |
| [art/handheld.svg](art/handheld.svg) | the handheld, vector, with a place for a picture |
| [art/screen.svg](art/screen.svg) | a drawn screen for the banner while there are no screenshots; `node scripts/store-art.js banner` makes the banner alone |
| [shots/shots.json](shots/shots.json) | the gallery in order: which screenshot, how it is framed, its words |
| [../CHANGELOG.md](../CHANGELOG.md) | what changed, for players |
| [../FAQ.md](../FAQ.md) | questions and answers, and the addons we work with; linked at the top of both pages. The short list of addons is also in the README and in `curseforge.md` |

Another logo: copy it over `logo/mark.svg` (one path has `class="lit"`: the gold one), then `node scripts/store-art.js logo`.

## Screenshots

`Shards_Shots/` is an addon for this only; it never ships. Link it once with `powershell -ExecutionPolicy Bypass -File scripts\link.ps1` and restart the game.

**The short way.** Stand somewhere pretty without players, type `/shots go` and wait a few minutes without touching anything. When the chat says
it is done: `/shots end`. A low character will do: empty bars, the bags, the bank and the click casting page are filled with examples, for the picture only. Then `node scripts/store-art.js all`: every picture is made and put into the main README.

**The windows** (spellbook, professions, map...) only you can open: after `/shots go`, `/shots tour` names one on the screen, waits until it is open, counts down
and takes it. `/shots skip` goes to the next, `/shots stop` ends it. **The other skin:** `/shots skins` reloads and takes a few scenes in it, from the same spot;
once more goes back to the default skin.

By hand, for a scene again or for what `go` can't do (your spellbook, professions, map, the wheel):

1. `/shots start`: a profile of its own with the defaults (`/shots start mine`: a copy of yours). Your profile isn't touched.
   Other players' names and chat bubbles are off meanwhile, and screenshots are PNG.
2. `/shots` lists the scenes. `/shots party`, then `/shots take`; `/shots next` goes on. `/shots take 5` counts down first,
   for what you have to hold (the wheel, LB).
3. `/shots end`: back to your profile, the game's settings as they were.
4. `node scripts/store-art.js all` does both: `collect` copies them to `shots/raw/` under the scene's name, then
   `shots` makes the gallery, puts the pictures into the main README and says what is still missing.

Do it three times:

| Set | Before | Scenes |
|---|---|---|
| Desktop | Gamepad UI off | `/shots go`, `/shots skins` twice, `/shots tour` |
| Gamepad | Gamepad UI on, `/shards size monitor` | `/shots go`, then close the chat with B: it starts then; `/shots tour` |
| Handheld | Gamepad UI on, `/shards size handheld`, `/shards screen deck` | `/shots go`, B in the same way; `/shots tour` |

Afterwards `/shards screen off` and your own `/shards size`.

Before publishing, look at each picture for real names: your character and guild, your bags, chat lines that came in after the
sample ones. A place without players and an evening sky look best. `raw/` stays out of git.

The gallery's pictures are kept under 2 MB each, CurseForge's limit: plain screenshots are JPEG for that.

Another gallery to try: `shots/<name>.json` and `node scripts/store-art.js shots <name>`; its pictures go to `shots/<name>/`, the main README stays as it is. `"frame": "grid"`
puts several shots into one picture, each with a label.

One picture without scenes: `node scripts/store-art.js frame <picture> <out.png> "Title" "Text"`.

## Changelog and release

1. While working: a line under **Unreleased** in `CHANGELOG.md` for what a player notices.
   `node scripts/release.js draft` lists the commits since the last release, in case something was forgotten.
2. Everything is on `main` on GitHub. Then **GitHub > Actions > New version > Run workflow** and pick the kind:

   | Kind | For | 0.2.0 becomes |
   |---|---|---|
   | beta | trying it out: a beta file, not offered to everyone | 0.3.0-beta.1, then beta.2 |
   | patch | fixes | 0.2.1 |
   | minor | new things | 0.3.0 |
   | major | a big change | 1.0.0 |

   A version that was never released comes first itself: the first run gives 0.2.0 (or 0.2.0-beta.1). A full version after
   betas takes their notes in.
3. It checks everything, writes the version into every `.toc`, moves Unreleased under it, commits, tags, and starts
   `release.yml`: the zip goes to GitHub Releases and CurseForge with that version's notes. Afterwards `git pull`.
4. The same from the PC: `node scripts/release.js beta` (or `patch`, `0.3.0`...), then the `git push` line it prints. Nothing leaves
   your PC before that line.
5. If it says `store/` changed: paste the description and update the gallery by hand. CurseForge's upload API takes files only.

To try the build without publishing: GitHub > Actions > Release > Run workflow; the zip is kept with the run.

### Who can do what

Only the owner has write access, so only they merge, tag and release; anyone else can open issues and pull requests from a
fork. **Don't add collaborators** if that should stay so: a personal repository gives them the right to merge and push. Besides that:
- both release workflows run only for the owner; a fork's pull request runs its checks only after the owner's approval, and never sees secrets
- Actions may use GitHub's own actions and the packager, which is pinned to a commit (update it by hand in `release.yml`)
- rules on GitHub (Settings > Rules): `main` can't be deleted or force-pushed, `v*` tags can't be moved or deleted, except by the owner

## Setting it up, once

- [ ] In CurseForge's form under Project License: Custom License, the text of `LICENSE.md`
- [ ] The CurseForge page has it all: avatar `logo/avatar-400.png`, description `curseforge.md`, gallery `shots/`, issue tracker
      and source links
- [ ] GitHub > Settings > General > Social preview: `art/social.png`
- [ ] Optional: Wago Addons, `## X-Wago-ID: <id>` and the secret `WAGO_API_TOKEN`

CurseForge's rules that touch us: the name can't contain the game's name, a class or a version; the text is in English; no
links to downloads elsewhere; donation links only at the bottom; every file needs a changelog; the CurseForge app lists a project only once it
has a file of type Release, so betas alone aren't found there.
