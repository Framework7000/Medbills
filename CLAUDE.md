# MedBills — project memory (read this first, every session)

Claude Code loads this file by itself. It is the A-to-Z memory of the
project. History and older detail: `HANDOFF.md` (newest sections on top),
then `README.md`, `INSTALL.md`, `catalogue/README.md`.

## Who and what

- **MedBills (Nuskha PMS)**: a pharmacy billing + stock app, built for
  **Yash Medical, Napier Town, Jabalpur (M.P.)**, run by **Yash bhaiya**
  (the owner's brother).
- **Aryan** (the owner/developer) chats with Claude in **Hinglish**. Reply
  in short, plain Hinglish. He wants Claude to do everything, check
  everything more than once, and say honestly what was not tested.
- Devices in the shop:
  - **Windows laptop = the counter** (billing, stock, purchases, reports,
    printing). Installed from `MedBills-Setup.exe`.
  - **Android phone (Motorola G57 Power) = the scanner**. It opens on Scan
    (Smart Scan camera) and sends medicines / bill photos to the counter.
  - iPhone was dropped (free Apple ID = reinstall every 7 days).
- All devices share one live Firestore store: Firebase project
  **`medbills-176df`**, store id **`store_primary`**.
- Web build is a demo only (local demo data in the browser).

## Repo, branch, push

- GitHub `framework7000/medbills`, branch **`claude/medbills-repo-t8ueeh`**
  (it is also the default branch). Never open a PR unless asked.
- **Push is blocked (checked 10 Dec 2026). Why:** the session's GitHub token
  is **read-only** for this repo: `gh api repos/Framework7000/Medbills --jq .permissions`
  → `{"pull":true,"push":false,…}`. The proxy tunnel is fine (CONNECT 200,
  fetch works); the egress proxy answers `403 Forbidden` to the git push
  itself. `add_repo` with push access is refused ("Unauthorized Access"),
  and the GitHub MCP is retired. Do **not** try to get around it.
  **Fix (only Aryan can do it):** on GitHub → Settings → Applications →
  Installed GitHub Apps → *Claude* → Configure → repository access must
  include `Medbills` with **Contents: Read and write**; and reconnect GitHub
  at https://claude.ai/customize/connectors?auth_start=github&auth_start_force=1
  granting write; then start a **new session** (the repos/permissions are
  fixed when a session starts). A new session is fine only after the
  unpushed commits below reached GitHub — they live only in the old
  container. Check first: `gh api repos/Framework7000/Medbills --jq .permissions`
  must show `"push":true`, and `git ls-remote origin` / `git push --dry-run`.
- **Until then, the working route** (Aryan does one thing on his Mac):
  1. Commit locally (trailers below).
  2. `scripts/make_push_script.sh <out>.sh "what is in it"` writes ONE file
     (the commits are inside it as base64).
  3. Test it on a throwaway bare remote: `git init --bare r.git`,
     `git -C r.git config receive.shallowUpdate true`, clone, check out
     `origin/<branch>` there, point `origin` at `r.git`, push, make a fake
     `$HOME` with `MedbillsApp` -> that clone, run the script with
     `HOME=… bash <out>.sh`, then `git diff <your HEAD>` must be empty.
  4. Send it (SendUserFile). He downloads it and runs ONE line:
     `bash ~/Downloads/<out>.sh` (pulls, applies, pushes; prints `4/4 Ho gaya`).
     He dislikes guides and zips: give the file and that one line only.
  5. After he says "push ho gaya": `git fetch`, check `git diff HEAD origin/<branch>`
     is empty, `git reset --hard origin/<branch>` (hashes differ after
     `git am`), then watch CI.
- CI check (GitHub MCP is gone; use `gh api`, REST only):
  `gh api repos/Framework7000/Medbills/actions/runs?per_page=1`, then
  `…/runs/<id>/jobs`; logs: `gh api repos/…/actions/jobs/<id>/logs`.
  This session cannot cancel or re-run (403); Aryan does that on GitHub.
- Commit trailers: the ones the session's system reminder gives. Never put
  a model name anywhere else in the repo.

## CI and releases (`.github/workflows/`)

- `build.yml` builds Windows (installer + 5× install/open/uninstall check),
  Android APK (+ 5× emulator install check), macOS, iOS (no codesign), web,
  then publishes the **`latest-build`** prerelease:
  `https://github.com/framework7000/medbills/releases/tag/latest-build`
  (`MedBills-Setup.exe`, `MedBills-Android.apk`, …).
- Android signing key lives in the Actions cache
  (`medbills-android-signing-key-v1`, created 3 Nov 2026, run #32).
  `keep-signing-key.yml` touches it twice a week so it never expires. The
  APK version code = `github.run_number`, so each build installs as an
  update. If the key is ever lost: one uninstall/reinstall on the phone.
- `ios-testflight.yml`: needs a paid Apple account; not in use.
- The release waits for ALL jobs, Windows and the Android emulator check
  included. 28 Nov 2026: Windows failed with `C2220 warning treated as
  error` (C4238 in firebase_auth's C++) on code that built on 14 Nov,
  because GitHub's Windows runner compiler changed. Fix: no `/WX` in
  `windows/CMakeLists.txt` (`APPLY_STANDARD_SETTINGS`). The same day the
  `android-install-check` emulator died ~30 s after the app opened and adb
  then waited for hours (normally ~5 min): the job now has
  `timeout-minutes: 20`, the emulator runs with `-gpu swiftshader_indirect`,
  and the script stops with "emulator stopped responding" instead of
  hanging; fix by "Re-run failed jobs" on GitHub (this
  session cannot cancel or re-run: 403). If a job breaks with no code
  change, read its log first (`mcp__github__get_job_logs`) before touching
  code.

## Toolchain and checks (run all before saying "done")

- Flutter **3.47.4**. In a fresh cloud container it may be missing:
  download `flutter_linux_3.47.4-stable.tar.xz`, extract to `/home/user`,
  `export PATH=/home/user/flutter/bin:$PATH`,
  `git config --global --add safe.directory /home/user/flutter`.
- `flutter analyze` → must say "No issues found!".
- Tests as CI runs them: `flutter test $(ls -d test/*/ | grep -v -e _e2e -e _shots)`
  (≈250 tests, all must pass).
- Firestore rules in the real emulator:
  `cd firestore_rules_test && npx --yes firebase-tools@13 emulators:exec --project medbills-176df --only firestore "node rules_test.mjs"`
  (90/90).
- Screenshots for looking at the UI: a scratch test `test/_shots/` (kept
  out of git via `.git/info/exclude`, like `test/_e2e/`) pumps screens at
  phone and desktop sizes and writes PNGs; load the Phosphor and Poppins
  fonts in it or icons/text render as boxes.
- Nothing is ever tested on the real phone/laptop from the cloud: say so.

## Architecture (lib/)

- `main.dart`: Firebase start; native apps never fall back to demo data.
- `data/`: `pharmacy_repository.dart` (interface),
  `firestore_pharmacy_repository.dart` (live, transactions),
  `local_pharmacy_repository.dart` (demo/tests), `auth_service.dart`,
  `repositories/global_catalogue_repository.dart` (drug schedules),
  `repositories/india_catalogue.dart` (2,45,894 Indian medicines,
  `assets/catalogue/india.tsv.gz`; never write it to Firestore).
- `domain/models/`: medicine, batch, sale_invoice, sale_return,
  purchase_record, bill_scan, supplier_account, store_profile, app_user, …
- `domain/services/`: billing_calculator (GST, discount spread),
  checkout_engine, fefo_selector, sale_edit, stock_receipt,
  stock_adjustment, supplier_ledger, day_book (+ `summaryText`),
  profit_loss_service, order_list (shortbook), medicine_form (icon kind),
  supplier_bill_parser, bill_reading_merge, photo_clean, distributor_match,
  ocr_text, pack_label_parser, scanned_code / gs1_parser (codes),
  smart_scan_classifier, schedule_h1_compliance, amount_words, …
- `platform/`: bill_photo_native (upright photo + reading), photo_compress,
  text_reader (ML Kit), code_reader, invoice_pdf, whatsapp_bill, bill_share.
- `state/`: `providers.dart` (Riverpod), `cart.dart`, `appearance.dart`
  (theme + text size, saved in SharedPreferences).
- `presentation/`: `app.dart`, `theme.dart` (`AppColors`, `buildThemeFor`),
  `home_shell.dart` (rail on desktop; 4 tabs + More on phone; Stock badge;
  "New supplier bill" pop-up on the counter), screens per area
  (billing, sales, inventory, purchases, accounts, reports, settings, scan,
  customers), `widgets/common.dart` (SectionHeader, MedicineIcon,
  EmptyState, AsyncBody, Pill…), `widgets/charts.dart` (own charts).
- `firestore.rules` + `firestore_rules_test/`: rules proven in the emulator.
- `scripts/`: admin scripts; need the service-account key **by path only**.

## Features (what exists)

- **Billing**: search / barcode / phone scan → cart (FEFO batches), packs +
  loose, price below MRP (never above), line and bill discount (spread so
  GST is right), Cash / UPI / Card / Cash+UPI split, Rx & Schedule H1
  register, WhatsApp bill (PDF/PNG), A4 invoice with logo/signature/seal.
- **Bills**: history, cancel with reason (never delete), **edit a bill**
  (same number/date, old one marked replaced), returns (stock back).
- **Returns** (own menu item, owner/pharmacist): **Return medicine without
  a bill** (pick medicine, batch, packs/loose, amount at MRP or typed, cash
  /UPI) or find the bill (number, customer, mobile, medicine) → return
  dialog; returns of the last 30 days. Billing has **Return medicine** too:
  the medicine handed back shows as a minus line, "To pay" = bill − returns;
  on Complete the sale is saved as sold, then `returnMedicines` (saleId set)
  puts stock back and raises the sale's `refundedPaise`. No-bill returns are
  `saleReturns` docs with `saleId ''`, lines with `lineIndex −1`
  (`loose_return.dart`). No rules change was needed (emulator 95/95).
- **Stock**: list with filters (All/Low/Out/Expiring), stock value card,
  batch edit, stock count adjust, medicine icons by form, and on each
  medicine a **Stock story** (`medicine_ledger.dart`), below its batches:
  month chips (All time / each month with anything), figures for the chosen
  period (came in + free, sold units/bills, business ₹ + profit for the
  owner, returned, left now), a **Month by month** table (tap a month),
  where it came from (per supplier + every receipt with batch/bill no.) and
  every bill. It reads **every bill ever** (`allSalesProvider` via
  `salesBetween(2000..)`, with the live latest 300 laid over it =
  `everySaleProvider`), **every return** (`allReturnsProvider`) and **every
  receipt of that medicine** (`purchasesOfProvider` → `purchasesOf`). Never
  use `recentSalesProvider` (latest 300) for totals: that bug showed 5 sold
  when 11 were. Returns come off the month they were taken (like the day
  book). Reads = one per bill, once per app start, then cached;
  **Order list** (what to reorder, grouped by distributor, Copy / Send on
  WhatsApp, packs editable).
- **Reports**: period chips Today / Yesterday / This month / Last month /
  **the 12 months before** (one tap each, a whole month is named
  "November 2026") / Custom. **Top medicines** shows the top 10 by amount;
  **See all N medicines** opens `sold_medicines_screen.dart`: every medicine
  sold in the period (`medicine_sales.dart`, returns taken off), search,
  sort (most sold / highest amount / A–Z), tap → the medicine's story.
  (Asked for from a video of the Windows laptop on 4 Dec: "only the top
  ten, no way to see more or other months".)
- **Purchases**: enter by hand, receive stock, distributor field, scanned
  supplier bills (photo from phone → review on counter → receive lines),
  with a **search box** on the scanned-bills list.
- **Purchase & Payment**: supplier bills (cash/credit/opening, due dates),
  payments, what is owed, reminders badge.
- **Reports = P&L / day book**: sales by mode, returns, purchases,
  payments, charts, **Share summary** on WhatsApp.
- **Settings**: store details, bill look (logo/signature/seal), Udhaar on/off
  (off by default; not used by this shop), **Appearance**: 6 colour themes
  (green, ocean, teal, royal, maroon, graphite) and 3 text sizes; account.
- **Scan (phone)**: one Smart Scan camera, no modes: codes first (GS1,
  e-invoice QR, H2 QR), else read text, decide pack vs bill, send to counter.

## Supplier-bill reading (the part that keeps needing work)

- Photo → EXIF/sideways fix → ML Kit read → **upside-down vote**
  (`SupplierBillParser.isUpsideDown`: ML Kit line angles, which way the
  table reads better (`readingScore`), header marks above footer marks
  (`layoutScore`)). The same decision turns both the kept photo and the
  reading. Read twice (raw + cleaned) and merged; disagreeing figures are
  left blank, never guessed.
- Address / phone / GSTIN / licence rows are never item rows; long whole
  numbers are never prices; absurd totals are dropped.
- Blur: `sharpness()` in `photo_clean.dart` (limit `blurrySharpness`);
  the second reading is sharpened (`sharpen`, stronger when blurred). A
  blurred photo: the phone says "take a clearer one", the kept text starts
  with `blurryPhotoNote` and the review screen warns. Both readings' full
  text are saved with the bill (`ocrText`).
- Camera is `ResolutionPreset.veryHigh` (1080p). Going to `ultraHigh` would
  read small print better but makes live barcode frames 4× heavier: only
  change it after trying it on the Motorola phone.
- Review screen: photo with a turn button and full-screen view.
- Tests: `test/domain/bill_reading_test.dart` (real Ankur Distributors bill,
  upside-down cases). Add every real failure as an OCR-text fixture (not
  the photo).
- Text reading is **on-device only** (owner's rule: no cloud AI/OCR, for
  patient privacy).

## UI rules Aryan has set (follow them everywhere)

- Premium, minimal, professional. Few words; buttons say only what is
  needed (e.g. "Complete sale", no tick/icon inside main buttons).
- Icons: Phosphor **Bold** line icons (Fill only for a selected nav tab and
  the sale-complete tick). **No coloured boxes/circles/backgrounds behind
  icons**, no busy page backgrounds or background animations.
- Font: **Poppins** (bundled in `assets/fonts`, OFL licence).
- Buttons: rounded corners (12), soft shadow, gentle press animation, theme
  colour. Quantity steppers are a slim pill, not solid circles. Delete is a
  quiet grey trash that turns red only on hover/press.
- Motion (minimal, professional; all in `widgets/common.dart`, all off when
  the phone's "remove animations" is on via `reduceMotion`): `FadeSlideIn`
  for list rows (first 10 staggered), `RollingText` for changing numbers,
  `FadeOnChange` between tabs, `CountUpAmount` for totals; cart rows slide
  in and pulse on a quantity change; a theme change cross-fades and returns
  to the same tab (`homeTabProvider`). No bouncy or looping animations.
- Colours come from the chosen theme (`AppColors.primary` etc. are mutable,
  so don't make widgets using them `const`).

## Rules that never bend

- Never print, copy into the repo or commit a service-account key or any
  secret; use keys by path. Never use a secret key Aryan pastes in chat.
- Never delete live data or sales; cancel with a reason. Never invent stock
  or sales in the live store.
- Don't touch `users/{uid}` accounts, deploy Firestore rules, or ask for a
  new service-account key unless asked (the owner publishes rules himself:
  console → Firestore → Rules → paste → Publish).
- No login details in WhatsApp messages. Aryan's email is private.
- Messages for Yash bhaiya: very short, in Hinglish, with the download
  link, no greetings like "Happy Diwali" each time.

## Open items (update this list)

- **Unpushed (10 Dec 2026), only in the old cloud container until Aryan
  runs the push file:** "Medicine stock story: every bill, month by month"
  and the Reports months + "See all medicines" commit. Make the push file
  again with `scripts/make_push_script.sh` if the container is gone (the
  work would then have to be redone: so push first).
- Syrups/liquids stored with a wrong pack size show "19 × 30 + 25" (a 30 ml
  bottle counted as 30 units) in Reports/Stock. New receipts use
  `PackUnits.forCatalogue` (bottle = 1) but old medicines in the live store
  keep their stored `unitsPerPack`; a fix needs a data migration (owner's OK
  first: quantities are stored in base units).
- Real-device check of the bill scan fixes (upside-down, junk lines) on the
  Motorola phone + Windows counter.
- Aryan once showed a screenshot asking for a search bar "where it was";
  it was put on Purchases → Scanned bills. Confirm that was the place.
- More real supplier-bill photos (as OCR text fixtures) to tune the parser.
- Settings → "Update N medicines" (GST 5% / H1 fixes) still to be tapped once.
