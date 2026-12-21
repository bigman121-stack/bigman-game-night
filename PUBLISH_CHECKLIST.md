# Publishing Bigman Game Night — invite-only (Playtest) checklist

Roblox's current flow: a newly published game is **Playtest-only by default**
(only you + people you invite can play). Do NOT release it to Public until
you're ready — Publishing ≠ Releasing.

## 1. Open the place
`BigmanGameNight.rbxlx` is opened in Roblox Studio (or double-click it).

## 2. Publish it as a new experience (under YOUR account)
File → Publish. In the Game details window:
- **Name:** `Bigman Game Night`
- **Icon:** pick `Icon.png` in this folder (project root) — replace it with
  nicer art later if you like.
- **Genre:** Party (Subgenre: Minigame, if offered)
- **Description:** paste the text below.
Click **Save**. This creates the experience in the cloud under your account.

## 3. Keep it invite-only — do NOT go Public
When the publish flow asks Playtest vs Public, choose **Playtest**.
(You can double-check anytime in the Creator Dashboard:
your game → Publish settings → Manage Audience → Playtest tab.
"Early testers" is always enabled there; leave Public OFF.)

## 4. Invite your testers (up to 10)
People must already be your **Roblox friends** (similar-age rule applies,
or be Trusted Friends). Then either:
- Studio: **File → Invite early testers**, or the **Collaborate** button →
  **Early testers** tab → search usernames → Invite, or
- Creator Dashboard: your game → Configure → Permissions → Early testers.

They get a notification + can use the "Copy link" button. **Private games
usually only open via the link** — send invites the link, not just the name.

Age check: if Roblox asks, complete the age check on your account first.

## 5. Optional: tester access for non-friends / more than 10 people
Creator Dashboard → your game → Publish settings → Manage Audience →
Playtest tab → turn on **Playtesters**. Then in Studio's Collaborate dialog
grant those users **Play** access. They open the game via its link.

## 6. Let published saves work in Studio (optional, for F5 testing)
File → Game Settings → Security → **Enable Studio Access to API Services**.
(Saves work automatically in the published game itself either way.)

## 7. Monetization (later — not needed for invite-only testing)
Shop items currently show "Coming soon!" because `Monetization.lua` IDs are
placeholder `0`s. To enable Robux items: Creator Dashboard → your game →
Monetization → create the passes/products listed in README.md, paste the
IDs into `src/ReplicatedStorage/Shared/Monetization.lua`, rebuild
(`py build_place.py`), and publish again. Also turn on Premium Payouts.

## Description text (paste into the publish window)
🎲🤠🃏 One hub, six party games! Step into the Bigman Game Night plaza and
jump through a portal: Deadeye Shootout, Color Crash, Dash Home, Giant
Chess, Mystery at Mallow Manor, and Realty Rumble. Bots fill empty seats so
you never wait — play solo or squad up with friends. Win matches to earn
coins and XP, level up, and show off in the cosmetic shop!

---
Going public later: Creator Dashboard → Publish settings → Manage Audience
→ Public, or complete the Content Ratings Questionnaire during release.
