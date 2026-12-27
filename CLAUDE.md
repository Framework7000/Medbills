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
- **Push works again (10 Dec 2026).** Until then the session token was
  read-only (`gh api repos/Framework7000/Medbills --jq .permissions` →
  `push:false`, git push → 403) until Aryan gave the Claude GitHub App write
  access. **Always check first:** that command must show `"push":true`, and
  `git push --dry-run` must succeed. Then just `git push -u origin
  claude/medbills-repo-t8ueeh` (no PR unless asked). Never ask for or accept
  a token pasted in chat: the fix is app permission, not a token.
- **If push is blocked again** (token read-only, 403): do not get around it
  (`add_repo` push access was refused as "Unauthorized Access"; the GitHub
  MCP is retired). Aryan fixes it: GitHub → Settings → Applications →
  Installed GitHub Apps → Claude → Configure → `Medbills` with Contents:
  Read and write, and reconnect GitHub at
  https://claude.ai/customize/connectors?auth_start=github&auth_start_force=1,
  then a NEW session. Meanwhile: `scripts/make_push_script.sh <out>.sh
  "what is in it"` writes ONE file with the commits inside; test it on a
  throwaway bare remote (`git init --bare`, `receive.shallowUpdate true`,
  fake `$HOME/MedbillsApp`), send it, and give him ONE line:
  `bash ~/Downloads/<out>.sh`. He dislikes guides and zips. After "push ho
  gaya": `git fetch`, `git diff HEAD origin/<branch>` empty, `git reset
  --hard origin/<branch>` (hashes differ after `git am`).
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
  **Until 27 Dec 2026 (#61) it was restored but never used**: Gradle looks
  elsewhere on GitHub's machines and made a new key for every build, so no
  phone could take an update over the old app. Since #62 the key is named in
  `android/app/build.gradle.kts`, the job stops if the app doesn't carry it,
  and `android-install-check` installs each build over the published one.
  Whatever the phone has from before must be uninstalled **once**.
- The `latest-build` release is kept and its files are replaced one by one
  (it used to be deleted first, so links were dead during a build). Actions
  from outside GitHub are pinned to a commit; jobs are read-only unless they
  ask for more.
- `ios-testflight.yml`: needs a paid Apple account; not in use.
- The release goes out as soon as tests, Windows, Android and the Android
  emulator check have passed; the Mac and iPhone files are added later by
  `release-apple`, if a Mac is free. They may fail (22 Dec 2026: GitHub had no Mac free, both jobs were
  "cancelled" after 15 min and the release was skipped); their files then
  stay the earlier ones. 28 Nov 2026: Windows failed with `C2220 warning treated as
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
  (528 tests, all must pass; run `test/domain test/data test/state` and
  `test/presentation` side by side, it halves the wait).
- Firestore rules in the real emulator:
  `cd firestore_rules_test && npx --yes firebase-tools@13 emulators:exec --project medbills-176df --only firestore "node rules_test.mjs"`
  (107/107).
- **The whole app for real**: `e2e/run.sh [rules file]` builds the web app
  against local Firebase emulators (project `demo-medbills`, can't reach the
  live store) and works it in Chromium by its buttons: two counters at once,
  internet off while completing, return, edit, cancel, receive stock, pack
  size (~3 min). Before a release that touches saving run it four times: with
  the repo's rules and with the ones published now
  (`git show 08670ba:firestore.rules`), each as the phone saves and with
  `DIRECT=1` (as the Windows counter saves). `WEB=dir` uses a build made
  before. It also runs `e2e/direct_saves_test.dart`: every kind of save.
- **How fast is it, on Windows**: push anything in `speed/` (see its README);
  `speed.yml` works the real app on a Windows machine without a graphics card
  and saves bills to a shop behind a slow line. It publishes nothing.
- Screenshots for looking at the UI: a scratch test `test/_shots/` (kept
  out of git via `.git/info/exclude`, like `test/_e2e/`) pumps screens at
  phone and desktop sizes and writes PNGs; load the Phosphor and Poppins
  fonts in it or icons/text render as boxes. Run them with
  `TZ=Asia/Kolkata`; also look at `devicePixelRatio` 1.25 (Windows laptops):
  edges between two pixels show seams there.
- **After every release build look at its photos** (artifacts
  `windows-install-check-screenshots`, `android-install-check-screenshots`):
  they show the real app on Windows and Android. `speed/tour.dart` photographs
  every page on an Android emulator (artifact `android-tour` of `speed.yml`).
- Nothing is ever tested on the real phone/laptop from the cloud: say so.

## Architecture (lib/)

- `main.dart`: Firebase start; native apps never fall back to demo data.
- `data/`: `pharmacy_repository.dart` (interface),
  `firestore_pharmacy_repository.dart` (live, transactions),
  `local_pharmacy_repository.dart` (demo/tests), `auth_service.dart`,
  `direct_transactions.dart` (how the Windows counter saves), `live_parts.dart`
  (long lists followed in parts), both: see "Speed",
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
  EmptyState, AsyncBody, Pill…), `widgets/charts.dart` (own charts),
  `widgets/motion.dart` (all light movement), `widgets/wheel_glide.dart` (the
  mouse wheel), `widgets/brand_mark.dart` (the app's mark in one colour).
- `firestore.rules` + `firestore_rules_test/`: rules proven in the emulator.
- `speed/`: the app that measures how fast this one is; no part of a release.
- `scripts/`: admin scripts; need the service-account key **by path only**.
  `scripts/app_icon.js` is the **app icon** (a bill with a capsule before it,
  27 Dec 2026): change the drawing there and run `node scripts/app_icon.js`; it
  writes all icon files (Windows .ico with 15 sizes, small ones drawn apart;
  Android for every shape and in one colour; Mac, iPhone, web; the installer's
  pictures). Then change `brand_mark.dart` to match.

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
  every bill. It reads **every bill ever** and **every return**
  (`salesInProvider(allTime)` / `returnsInProvider(allTime)`, see "Reading the
  past") and **every receipt of that medicine** (`purchasesOfProvider`).
  Never use `recentSalesProvider` (latest 300) for totals: that bug showed 5
  sold when 11 were. Returns come off the month they were taken (like the
  day book);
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
  (green, ocean, teal, royal, maroon, graphite), 5 places (forest, sea, reef,
  space, christmas: see "Places") and 3 text sizes; account.
- **Scan (phone)**: one Smart Scan camera, no modes: codes first (GS1,
  e-invoice QR, H2 QR), else read text, decide pack vs bill, send to counter.

## Counter help (Dec 2026)

- **Hold** (F4) and take up again; an unfinished bill comes back after a
  restart (`counter_bills.dart`, kept on the device by `device_notes`).
- **Bill again** on an old bill; a known mobile fills the name and offers
  "Add same medicines"; cash to give back; known doctors for H1; "Sent today"
  on the phone; bills grouped by day; 80 mm receipt print.
- **One id per save**: a sale, return, receipt or payment gets its record id
  before the first try and keeps it for the next (`startSaving`, `newId`,
  `saved_once.dart`). Never make a new id on a retry: that is how a bill was
  saved twice when the internet dropped before the answer.
- `saveMedicine(m, was: opened)` writes only what was changed: two people can
  edit one medicine at once. Another "Units per pack" with stock on the shelf
  asks which is right, the packs or the units (`_askStock`); never convert
  stock without that answer.
- Messages come up through `_front` / `MessageArea` / `messageMargin`, never
  over the main button. Payable and the button stay fixed at the bottom.

## Places (themes with a living picture)

- `lib/presentation/scenery/`: `art.dart` (`SceneSpec`, `SceneArt`), one file
  per place, `friends.dart` (two who live there), `scenery.dart` (`SceneClock`,
  `Scenery`), `top_bar.dart` (`TopBar` = the title bar of **every** screen),
  `scene_page.dart` (`ScenePage`, behind Billing, Scan, login). The sky is
  worked out from the clock alone (`domain/services/sky.dart`, Jabalpur).
- A new device opens in the forest; a colour chosen before stays plain, and in
  a plain colour there is no picture at all.
- Aryan's rule: on Billing the land lies along the **bottom** and fills the
  empty page (no box around it); medicines come from the top, over it.
- **Friends** (Aryan: "so user don't feel alone"): forest bird (doodhraj) +
  hare, ocean gull + dolphin, reef clownfish + crab, space astronaut + rover.
  A click on the open picture brings one over (beside an open bill too, where
  the picture goes on); a finished bill pleases them. `ScenePage` only *listens* (`Listener`), so no button can
  lose its click.
- **Christmas** (asked for on 24 Dec 2026): snowy village, tree with lights,
  Santa's sleigh and a penguin. `festive.dart` adds what no other place has:
  `FairyLights` along the top, the hat on the `ShopSign`, snow on the search
  box and cards (`SnowCapped`), "Merry Christmas" on 24–26 Dec (`wishFor`).
  It is chosen like any theme, never switched on by itself. Bills and PDFs
  never change with a theme.
- The rail is as wide as its longest word (wider with large text): a screen
  learns where it begins from `SceneWindow.left`, never from a fixed number.
  The picture over the rail (`_RailTop`) must be the same sky as beside it;
  `scenery_test.dart` measures the step at that edge (it must be ≤ 3).
- After changing `pubspec.yaml`, run one test file alone before the others:
  tests started side by side then spoil `build/unit_test_assets`, and the
  first test of every file fails with "ink_sparkle.frag". Cure: remove
  `build/unit_test_assets`.
- The clock (`SceneClock`) stands still until `main()` starts it: tests never
  move. It measures what a moving picture costs on this device. **Where that is
  light work (`easy`, under 7 ms) the picture goes on while somebody works**,
  behind an open bill and in the strips behind titles (at half the pace).
  Elsewhere it stands still with every key, click and scroll for 4 seconds and
  moves only on an empty bill. It rests after 5 minutes without a touch (a
  phone: 2), while hidden, with "remove animations" or the Settings switch off,
  and slows down or stops on a slow machine.
- The sun, the moon and all that flies keep below a bill that grows
  (`SceneArt.covered`, `Glide`); the friend in the air comes to look at a new
  medicine, at most every 18 seconds.
- What stands still is a photo (`prints.dart`): each art file says what is
  `behind`, which large soft things only sway and breathe (`veils`: northern
  light, sun rays, nebula), what hangs in the sky (`hung`: sun, moon, planet),
  what `drift`s, the `land`, and what is `alive`. Only what drifts or is alive is
  drawn live; the rest are prints, put down a little further on (`putScene`).
  Never draw a place anew for a frame in which nothing of it moved.
- **Never a gradient over three colours or more** (linear or radial, anywhere):
  Android's engine draws a stray line or dots just where one pair of colours
  ends (1.6.0 and 1.7.0 had it across the whole sky; found only by looking at
  the build's own Android photo). Use `paintSteps` or two gradients of two
  colours. `speed/seams.dart` looks for such lines in 1,860 pictures with
  Android's engine whenever something in `speed/` is pushed.
- White words on a picture need 4.5:1 at every hour: `scenery_test.dart`
  measures the pixels for all places and 24 hours. Nothing dark is written
  straight on a picture; lists over it lie on cards.
- A theme changes **in place** (`app.dart`): keep the widget tree the same with
  and without a place, or typed words and open pages are lost.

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

## Speed (26 Dec 2026: "super fast, lag hona hi nahi chahiye")

After the Christmas theme the counter was slow. Measured, not guessed; these
rules keep it fast. **A change to the look or to loading is measured again.**

- Whatever changes, the **whole window** is drawn anew. So: every movement is
  short or measured to be light; costly pictures are printed once; no
  `Opacity`/`Fade*` over anything large (it doubles the cost: lift a *veil* in
  the page's own colour instead, `Arrive`); no round `ClipRRect` around whole
  pages or lists (shape the first row instead).
- **Windows draws with Skia** (`windows/runner/main.cpp`), not with Impeller,
  Flutter's new default: the app opens 1.5 s sooner and no frame is late.
  Skia's price is a jolt of 40–400 ms when something shows for the first time,
  so `widgets/warm_up.dart` draws the everyday things behind the scenes at the
  start and the places once the shop is quiet; Settings shows its five pictures
  one frame after the other. `MedBills.exe --impeller` tries the other one. The
  phone uses Impeller.
- **One letter typed = one frame**, in every theme (`scenery_test.dart` counts
  them). A `Theme` made inside a `build` must come out *equal* each time
  (`WidgetStateProperty.fromMap`, never a function): buttons glide to colours
  that differ, and that was 13 frames for every letter.
- **On Windows the Firebase plugin holds the whole app up** while a
  transaction reads: one trip to the server per record, a bill with five
  medicines twelve times. So the counter saves over Firestore's web address
  (`data/direct_transactions.dart`): all records in one question, all writes
  in one more. Same promises (nothing half saved, run again when something
  changed meanwhile, same rules), and the SDK's way whenever this one doesn't
  work. A new transaction must first name what it is going to read
  (`_ahead(tx, [...])`), or it is right but slow. The phone uses the SDK.
- For every change the Windows plugin hands over *all* records of a followed
  query again. Long lists are followed in parts (`live_parts.dart`): batches
  by medicine, bills/purchases/scans as "today" and "before". Records that did
  not change stay the same objects, and so do the summaries made of them
  (`StockSummary.index(before:)`).
- History is read 300 records at a time, so that the screen is never held up.
- What nobody sees is not built: sections are made when first opened, and
  sleep while another is open (`widgets/sleeper.dart`). They keep their state.
- The list of all Indian medicines is searched beside the app, not in it
  (`india_search.dart`, an isolate; 5 minutes after the last use it goes).
- A long page shows its first dozen rows and "Show more"; never fifty rows in
  one `Column`.

## Reading the past (Firestore reads cost money)

- `StoreHistory` (`state/providers.dart`) + `SpanCache` (`span_cache.dart`):
  every stretch of time is read **once per app start**; asking for a wider
  one reads only the gap. New, cancelled, edited bills and returns come in
  live over it (`watchSalesCancelledSince`, `watchSalesEditedSince`,
  `watchReturnsSince`). Reports, stock story, order list, Bills and Returns
  all use `salesInProvider(span)` / `returnsInProvider(span)`; `complete` is
  false when it was read offline (`OfflineNote` + Try again).
- One bill, however old, is followed live with `saleProvider(id)`.
- Bills / Returns search shows the latest 300; "Search older bills" reads all.
- Phone scans older than 2 days are not read (`recentScans`).
- Only single-field queries: `firestore.indexes.json` is empty.

## Counter and phone scans (don't break these)

- Scans that arrive while a bill is being saved, or before stock has loaded,
  **wait** (`_waitingScans`) and then go on the next bill; `finish(saved)`
  removes only what was sold. Undo takes back exactly the batches it added.
- The scanned-bill review follows the live draft: a line received on another
  device, or before the internet dropped, is never received twice.

## UI rules Aryan has set (follow them everywhere)

- Premium, minimal, professional. Few words; buttons say only what is
  needed (e.g. "Complete sale", no tick/icon inside main buttons).
- Icons: Phosphor **Bold** line icons (Fill only for a selected nav tab and
  the sale-complete tick). **No coloured boxes/circles/backgrounds behind
  icons**, no busy page backgrounds. The only moving background is the
  picture of a place (above), slow and quiet; working lists stay plain.
- Font: **Poppins** (bundled in `assets/fonts`, OFL licence).
- Buttons: rounded corners (12), soft shadow, gentle press animation, theme
  colour. Quantity steppers are a slim pill, not solid circles. Delete is a
  quiet grey trash that turns red only on hover/press.
- Look (`theme.dart`): no letter spacing (Poppins is wide already), screen
  titles 19, inputs/buttons 12 round, cards with a whisper of shadow,
  dialogs 20 round. A theme text style has **no size of its own** until
  `Theme.of`: give one when using it inside `buildTheme` (titles were 14 for
  months because of this). A medicine's name is never cut to one line on a
  bill (its strength must show).
- Shared pieces: `rowArrow`, `ButtonSpinner`, `LoadingRows` (pale rows while
  loading), `quietDelete`, `OfflineNote`, `SearchOlderButton`.
- Screenshot tests: set `debugDisableShadows = false` or shadows are drawn
  as thick borders.
- Motion: beautiful, short, and **never in the way of work** (Aryan, 27 Dec:
  "achha dikhna chahiye aur lag nahi karna chahiye"). Everything can be read and
  clicked from its first moment; no letter typed ever starts one. What there is
  (`widgets/motion.dart`, `common.dart`, 70–420 ms): `PageBody` (what a page
  shows comes up below its title; every new page needs it), `Arrivals` +
  `Arrive` (rows and tiles one after the other, when a page or section opens or
  a filter is tapped), `TravelRoute` (a medicine's icon flies to its page and
  back), `PrintedOut` (a saved bill slides out like paper), `CountUpAmount`
  (never for what the customer pays), `RollingText`, `Reveal`, `DrawnTick`,
  `ChartEntrance`, cart rows that glide in and light up. The **mouse wheel
  glides** (`ShopBinding` in `main.dart` hands each notch on in small steps).
  All off when the device's "remove animations" is on or the device is slow
  (`reduceMotion`, `SpeedGuard`). No bouncy or looping ones.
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

- **1.7.0 brought back** what 1.6.0 had given up for speed, each part made
  light and measured again on Windows (HANDOFF.md, 27 Dec). Still as in 1.6.0:
  most stars stand still (every third one twinkles), pages open without fading
  into each other, going back takes no time.

- Syrups/liquids with an old stored `unitsPerPack` (30 for a 30 ml bottle):
  **fixed as display only** (Aryan: "purana data ko kuch nai hona chahiye").
  `PackUnits.describeFor(units, perPack, label)` shows whole bottles
  ("19 + 25 loose") instead of "19 × 30 + 25" in Stock, Reports, Order list,
  Billing, Purchases, Scan. Stored data is untouched. Settings →
  "Update N medicines" now corrects GST / H1 only; it never touches pack
  sizes or stock. Old sale lines (invoice/PDF/return dialog) still use
  `describe` (no label on a sale line).
- Real-device check of the bill scan fixes (upside-down, junk lines) on the
  Motorola phone + Windows counter.
- Aryan once showed a screenshot asking for a search bar "where it was";
  it was put on Purchases → Scanned bills. Confirm that was the place.
- More real supplier-bill photos (as OCR text fixtures) to tune the parser.
- **Rules to publish by the owner** (22 Dec 2026): a counter can only carry
  its own user's name; an undone scan can't become "done". The app works with
  the old rules too.
- The repo is public: never write an open security gap here; tell Aryan in
  chat.
