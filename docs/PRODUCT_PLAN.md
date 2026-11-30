# Product plan: freemium, payments, desktop and browser autofill

> **Status: idea stage. Nothing here is confirmed.**
> Recorded 2026-12-01 from a planning discussion. The advice below is kept
> exactly as given. Check pricing and store-policy details again before
> acting on them, because they change.

## The original ideas (owner's words, summarised)

- Make Citadel a freemium app.
- Free tier ideas: "standard 64-bit encryption" only, max 5 MB upload, no way
  to archive, no backup, limited devices.
- Payments possibly through Razorpay.
- A desktop app ("an exe") for Windows, macOS, Linux and more later.
- Question: could a desktop app also autofill in browsers through an
  extension?

---

## Advice as given

Overall the plan makes sense, but two parts of the free tier would hurt you, and I'd change the order you build things in.

### The free tier

**Don't weaken encryption for free users.** There's no "64‑bit" encryption in the app. You may be thinking of the "64 MB" on the key-strength setting. That's how much memory is used to stretch the master password, not the encryption strength. Everyone's data is encrypted with the same 256‑bit key. Making it weaker for free users would be a serious mistake:
- In a security product, "we deliberately protect free users less" is the headline that kills the brand. If a free user's data leaks, it's on you.
- You'd have to maintain two crypto paths, and re-encrypt everything whenever someone upgrades.
- No serious competitor does this. Bitwarden, Proton Pass and 1Password give everyone the same encryption.

Rule of thumb: **charge for convenience, capacity and things that cost you money. Never charge for safety.**

How I see the rest of your list:

| Idea | My view |
|---|---|
| 5 MB uploads | Fine. Files cost you real storage. Better still, set a total cap (say 100 MB free) as well as a per-file cap. |
| No archive | Archiving costs you nothing and it feels petty to users. Keep it free. |
| No backup | Keep the local encrypted export free. Locking people's data in feels hostile, and they need a way out. Charge for automatic cloud backups with version history, which do cost you storage. |
| Limited devices | Your strongest conversion lever, and also the most hated one. LastPass lost many users over it. Bitwarden's free plan allows unlimited devices, and that's who you compete with. I'd allow **2 devices** free. |

### What I'd put in premium

- Unlimited devices.
- More file storage: 1–2 GB total, up to 100 MB per file.
- Automatic encrypted cloud backups with 30‑day history, plus a change history for each item.
- **Email breach monitoring**: checking whether your email address shows up in new breaches. It costs you a paid data subscription, so it's legitimately premium. Checking passwords against known breaches should stay free.
- Built-in authenticator codes. Bitwarden charges for these, and they convert well. It's debatable, though, because you've already merged them into the vault.
- **Emergency access**: a trusted person can request access after a waiting period.
- **Family plan** with shared folders. This is the biggest money-maker in this market, but it needs per-user sharing keys, which is a significant build.
- Priority support.

**Pricing for India:**
- **Premium:** ₹49/month or ₹399–499/year.
- **Family** (up to 6 people): about ₹999/year.

For reference, Bitwarden Premium is about $10 (roughly ₹850) a year, so you can't charge much more without a clear advantage. Prices should include 18% GST.

### Razorpay: fine for the web, not inside the Android app

- **Inside the Play Store app:** Google requires its own billing for digital subscriptions. India allows an alternative billing option alongside it, but Razorpay can't be the only way to pay. Apple is stricter still.
- **Website and desktop:** Razorpay is ideal there. It supports UPI AutoPay for subscriptions.
- **Unlock premium on the server:** every purchase should be verified by your backend, which then marks the account as premium. Limits like device count, storage quota and file size have to be enforced by the server and security rules, not just the app. Some of this already exists: uploads are size-capped by the server. These policies change often, so check the current Play rules before you build.

### Desktop app

- **Doable from the same code:** Flutter builds Windows, macOS and Linux apps from this codebase. It's more than "an exe", though.
- **Code signing:** you'd need a Windows certificate, or users get "unknown publisher" warnings. macOS needs an Apple developer account (about $99 a year) to notarize the app.
- **Per-platform security:** secure key storage, biometric unlock (Windows Hello, Touch ID), screen protection and clipboard clearing all need separate work on each platform.
- **Linux is the real catch:** the cloud database SDK the app uses for sync doesn't officially support Linux, and Windows support is limited. Desktop sync may need to go through your own server instead.

### Browser autofill

Yes, and there are two ways to do it:
1. **The extension talks to the desktop app** through a browser feature called native messaging. 1Password works this way.
2. **The extension is a full app in its own right.** Bitwarden works this way. It works on every OS, Linux included, without a desktop app at all.

Either way:
- The extension has to be written in JavaScript/TypeScript. Flutter isn't practical for extensions.
- The encryption is reusable: the same crypto library exists for JavaScript, so data stays compatible.
- Autofill is where password managers get hacked. Safe autofill needs exact domain matching (stops look-alike phishing sites), no filling inside hidden or cross-site frames, and nothing filled without a click. Researchers have recently tricked many major password managers into leaking data through autofill. Get it reviewed by someone else.

### The order I'd build in

1. **Android autofill first.** It's the biggest gap right now. A password manager without autofill on the phone gets uninstalled quickly. Passkey support should follow, using the provider API built into Android 14 and later.
2. Launch on Play with the free tier above and Play's own billing.
3. **A standalone browser extension** before a desktop app. It reaches every desktop sooner and is where people actually need autofill.
4. A desktop app later, plus a website subscription paid through Razorpay.
5. **An independent security audit before charging money.** Your users' trust depends on it.

The product direction is sound. The two changes I'd push hardest on: keep encryption identical for everyone, and make autofill your next big feature rather than paid tiers or desktop.

---

## Proposed tiers at a glance

| | Free | Premium (₹49/mo or ₹399–499/yr) | Family (~₹999/yr, up to 6) |
|---|---|---|---|
| Encryption | Same 256-bit for everyone | Same | Same |
| Passwords, notes, cards | Unlimited | Unlimited | Unlimited |
| Devices | 2 | Unlimited | Unlimited |
| Files | 5 MB each, ~100 MB total | Up to 100 MB each, 1–2 GB total | Per member |
| Archive | Yes | Yes | Yes |
| Local encrypted export/import | Yes | Yes | Yes |
| Password breach check | Yes | Yes | Yes |
| Automatic cloud backups + 30-day history | No | Yes | Yes |
| Item change history | No | Yes | Yes |
| Email breach monitoring | No | Yes | Yes |
| Built-in authenticator codes | Open question | Yes | Yes |
| Emergency access | No | Yes | Yes |
| Shared folders | No | No | Yes |
| Priority support | No | Yes | Yes |
