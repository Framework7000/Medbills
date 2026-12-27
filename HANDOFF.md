# Handover — continue MedBills on a local machine

Read this first, then `README.md`. Branch: `claude/medbills-repo-t8ueeh`
(GitHub: Framework7000/Medbills). Everything below is pushed.

## 27 Dec 2026: 1.7.2 — updates install over the old app on the phone

- Every APK so far carried a signature of its own (the permanent key was
  restored but not used, see CLAUDE.md, "CI and releases"): Android refuses
  such an update ("App not installed"). Now named in the Gradle file and
  checked in every build. The app on the shop's phone has to be uninstalled
  once; all data is in the store, only the sign-in is asked for again.

## 27 Dec 2026: 1.7.1 — no stray line across the phone's picture

- Seen in the build's Android photo: one bright row across the sky, in 1.6.0
  and 1.7.0. Android's drawing engine goes wrong where a gradient over three
  colours passes from one pair to the next. All of them are now made of steps
  of two colours (`paintSteps`, `glow`), and `speed/seams.dart` looks for such
  lines on an Android emulator (job `android-pictures`): the old way showed one
  in 45 of 96 pictures, the new way in none of 1,860.
- The sky's colours pass into each other in a bend; the corner was seen as a
  faint band. `speed/tour.dart` photographs every page on that emulator.

## 27 Dec 2026: 1.7.0 — new icon; movement is back, and light

- New app icon (bill + capsule) on every device, in the installer and as the
  mark inside the app: `scripts/app_icon.js`, `widgets/brand_mark.dart`.
- Aryan: "achha dikhna chahiye aur lag nahi karna chahiye". What 1.6.0 had
  dropped is back in a form that costs little: pages and rows come up out of
  the page's colour (a veil, no fading), amounts count up, the saved bill
  slides out, a medicine's icon flies to its page, the mouse wheel glides.
- The picture goes on behind an open bill where the clock finds it light work
  (`SceneClock.easy`); on a slow machine it keeps still as in 1.6.0.
- Measured on Windows without a graphics card (`speed/`), everything moving:
  a frame takes 3 to 5 ms of the 16 there are, 0 to 2 late ones in a step
  (Settings opened for the first time: 5), typing and scrolling none. A bill
  of five medicines is saved in 0.2 s, and the app never stands still.
- On a phone a message no longer lies over the next section's button.
- Not tried on the shop's own laptop and phone.

## 26 Dec 2026: 1.6.0 — fast (rules and reasons: CLAUDE.md, "Speed")

- Yash bhaiya: "slow ho gaya" after the Christmas theme. Two causes, both
  measured on a real Windows machine: the picture was drawn anew with the
  whole window for every letter; and saving a bill held the app up once for
  every record it reads (the Firebase plugin for Windows).
- Now the picture stands still while somebody works, a letter is one frame,
  lists and tabs are simply there, and a bill is saved in two short trips.
- `speed/` + `.github/workflows/speed.yml` measure it again at any time.
- Not tried on the shop's own laptop and phone.

## 24 Dec 2026: 1.5.0 — Christmas theme

- Settings → Appearance → Christmas (first in the list). See CLAUDE.md.

## 24 Dec 2026: 1.4.0 — four places, friends, counter help (see CLAUDE.md)

- Themes with a place (forest, ocean, underwater, space) in the light of the
  hour; two small friends in each answer a click. Plain colours unchanged.
- Hold bill (F4), unfinished bill comes back, Bill again, known customer,
  cash change, Sent today, bills by day, 80 mm receipt, new app icon.
- One id per save: nothing is saved twice when the internet drops.
- Not tried on the real laptop, phone or a real printer yet.

## 22 Dec 2026: full check — bugs, security, look (details in CLAUDE.md)

- Counter: scans during saving or before stock loads are no longer lost; undo
  takes back the right batches; F9 can't save twice; a broken phone link says
  so and reconnects.
- Scanned supplier bill open on two devices, or internet dropping half way:
  no line is received twice.
- Reports / stock story / order list count every bill and read each period
  only once; returns without a bill show at once; older bills can be searched.
- Security: no Android backup of patient data, tighter scan/counter rules,
  read-only CI jobs, pinned actions, no known-vulnerable packages.
- Look: proper title sizes, tighter text, soft cards, full medicine names on
  the phone, no holes in Reports, new More page, gentle chart/tick drawing.

## 28 Nov 2026: new look, themes, order list (see CLAUDE.md for the A-to-Z)

- `CLAUDE.md` at the repo root is now the project memory (auto-loaded).
- Order list / shortbook (`order_list.dart`, Stock → Order list), medicine
  icons by form (`medicine_form.dart`), Reports → Share summary.
- Appearance in Settings: 6 colour themes, 3 text sizes (`state/appearance.dart`,
  `buildThemeFor`). Font Poppins. Phosphor Bold icons, no boxes behind
  icons, text-only premium buttons, pill quantity stepper, quiet delete,
  gradient stock-value card and sale-complete banner.

## 27 Nov 2026: second recording — photo still upside down, junk line, ₹71 lakh total

- Which way up is now a vote (`SupplierBillParser.isUpsideDown`): ML Kit's
  line angles, which way the table reads better, and `layoutScore` (header
  marks — GSTIN, D.L. No., phone, bill no. — above footer marks — Net Amount,
  terms, signature). The same decision turns the kept photo
  (`prepareBillPhoto`) and the reading (`parse`), so they can't disagree.
- Address/licence/phone/GSTIN rows are never item rows; whole numbers over 5
  digits (phones, codes) are never prices; a bill total over ₹25 lakh, or 20×
  the lines, is dropped as a misread (a ₹71,97,602 "total" was shown).
- Photos are shrunk with pixel averaging (was nearest-pixel: jagged print)
  and kept up to 2200 px; the review shows them with smoothing and a "Turn
  the photo" button.
- Purchases → Scanned bills has a search box (supplier, bill no., GSTIN,
  medicine, batch).

## 14 Nov 2026: bill photographed upside down (found on a real bill)

A screen recording of a real Ankur Distributors bill showed: supplier read
as "Net Amount", one line with no batch and qty 0, and raw text with the
columns in reverse (amount first, batch last). The photo was upside down:
ML Kit reads each line's text correctly but its position is turned, so rows
came out right-to-left and the header was at the bottom. Fixes:
`OcrPage.turned180()` / `looksUpsideDown`; `SupplierBillParser.parse` also
tries the page turned half a turn and keeps it when it clearly reads better;
`prepareBillPhoto` turns the photo 180° and re-reads it (so the kept picture
is upright). Also: quantities printed "10.0+3.0" (decimal zero) are counts;
footer words (Net Amount, Total, Bank…) are never a supplier; bill numbers
labelled Inv. No./Memo No./Voucher No. are read. Test:
`test/domain/bill_reading_test.dart` ("a real distributor bill").

## 10 Nov 2026: edit a bill, Cash + UPI, sturdier supplier-bill reading

- **Edit a bill** (Bills → open a bill → Edit; owner/pharmacist only, not
  for bills with returns). The bill opens in Billing on a cart of its own
  (`openBillEditor`, a nested `ProviderScope` overriding `cartProvider`, so
  a half-made bill at the counter is untouched). Saving calls
  `PharmacyRepository.editSale`: one transaction puts the old bill's stock
  back, checks the corrected bill against that, saves it as a new document
  with the **same invoice number and date** (`revisionOf`, `editedAt`,
  `editedByName`), cancels the old one with the fixed reason
  `SaleInvoice.editedReason` (`isReplaced`: hidden in Bills, counted as
  neither a sale nor a cancellation), moves any udhaar, and writes a
  `sale_edited` audit entry. No rules change was needed.
- **Cash + UPI** (`PaymentMode.split`): type the cash received, the rest is
  UPI (`cashPaise` / `upiPaise` on the bill). Day book and P&L count each
  part under its own mode (`SaleInvoice.paidBy`).
- **Supplier bills**: every photo is read twice (as taken, and cleaned up:
  `photo_clean.dart`) and the readings combined (`bill_reading_merge.dart`:
  a figure the two disagree on is left blank, never guessed); turned pages
  are straightened before rows are grouped (`OcrPage.rows`). The supplier is
  matched to the shop's own distributors by GSTIN or name
  (`distributor_match.dart`), taken from a "Supplier:" label or the biggest
  print at the top, and is never the shop itself. Purchases → Take a photo
  uses the guided in-app camera (live hints, takes the photo by itself).
- **Android installs**: the APK is signed with one key kept in the Actions
  cache since 3 Nov (run #32); phones with an older build must uninstall
  once. `keep-signing-key.yml` reads the cache twice a week so GitHub never
  evicts it (it fails loudly if the key is ever lost). The version code is
  now the build number, so each build installs as an update.

## 7 Nov 2026: Yash bhaiya's shop list (v1.2.0)

Done, tested (181 Flutter tests; 88 Firestore-rules checks in the real emulator):

- **Billing:** a line can be sold below MRP (price per pack, −5/10/15/20%),
  never above. A bill discount (₹ or %) is spread exactly over the lines
  (`BillingCalculator.spread`), so GST is on what was charged. Saved on the
  sale: `SaleLine.mrpLinePaise`, `ratePaise`, `SaleInvoice.billDiscountPaise`.
  Old sales read as "charged at MRP".
- **Returns:** `returnSaleItems` → `saleReturns/{id}` (dated the day of the
  return, for daily figures), `sales.returnedUnits/refundedPaise`, stock
  back, udhaar reduced if chosen. A bill with returns can't be cancelled.
- **Stock count:** `adjustBatchStock` (managers, audit `stock_adjusted`),
  from the batch's stock chip. Stock value bar (`InventoryValue`).
- **Purchase & Payment:** `distributors`, `supplierBills` (cash/credit, old
  bills = `isOpening`, due date), `supplierPayments`. Receiving stock with a
  supplier name adds its cost to that bill in the same transaction
  (`StockReceipt.billAfter`). `SupplierLedger` works out what is owed
  (payments to a named bill first, then oldest first) and reminders.
- **Reports = P&L:** `DayBook` (sales by mode, returns, cash/credit
  purchases, payments, plus/minus, per day), donut + bar charts
  (`widgets/charts.dart`, no chart package), 3 tables.
- **Invoice:** estimate-style A4 with logo, signature and seal (Settings →
  Bill look; images kept on the store doc, ≤150 KB each), amount in words,
  bank details, terms. WhatsApp: PDF or PNG (phone share sheet; PC saves to
  Downloads\MedBills bills and opens the chat).
- **Scanning:** bill photos turned upright (EXIF + sideways-text check) before
  reading and keeping; MFG vs EXP; HSN never a qty/price; label tokens never
  a batch; qty > 999 = misread; unmatched names looked up in the India list.
- Decimal paid packs (4.5); distributor suggestions; recent medicines in
  Purchases; Edit-medicine overlap fixed; GST list 0/5/18.

**Owner must publish `firestore.rules` once** (console → Firestore → Rules →
paste → Publish). Until then stock still goes in (the supplier-bill part
falls back), but bills, payments and returns are refused.

Not done: real supplier-bill photos are still needed to tune the parser on
this shop's distributors' formats; CIMS data is proprietary (the 2.46 lakh
medicine list is already bundled).

## PLAN CHANGE (2 Nov 2026): Windows = counter, ANDROID = scanner

The owner dropped the iPhone because of the 7-day free-Apple-ID limit. The
brother uses an Android phone as the scanner and the Windows laptop as the
counter.
- **Windows** receives phone scans whenever MedBills is open: the counter
  auto-starts under the same id and name (`CounterMemory`). Switching it off
  in Scan (F3) is remembered. A supplier bill saved from the phone pops up
  as "New supplier bill … Review" (`HomeShell._announceNewBills`).
- **Android** starts on Scan and opens Smart Scan by itself
  (`PhoneStartup.scannerFirst`, off in tests via
  `test/flutter_test_config.dart`). It is one full-screen camera:
  - top: close, `SmartScanChip`, torch;
  - bottom: the result card, the round shutter, Done.

  The chip auto-picks the only online counter on first use and remembers
  it. Medicines go to the counter's bill at once. A bill photo or a bill's
  e-invoice QR ("Send to counter") goes to Windows for review; the phone
  never opens a review itself.
- CI: `android-install-check` installs, opens and uninstalls the APK 5
  times on an emulator (`.github/scripts/android_install_check.sh`). The
  release waits for it. The APK's signing key is kept in the GitHub
  Actions cache (`medbills-android-signing-key-v1`), so updates install
  over the old app. If that cache is ever evicted, a new key means one
  uninstall/reinstall.

## START HERE — state on 21 Oct 2026 (read this first)

The owner now chats in **one place: the Claude session running on the Mac**
(Remote Control, folder `~/MedbillsApp`, a fresh clone).
That session is the builder and the manager: it codes, tests, pushes,
checks CI, and installs on the iPhone XR. Keep this file current, because
it is the project's memory.

**Done and on GitHub (CI green, release `latest-build` built from 7bc251e):**
- `30ae956`: GST 12% → 5% (rates from 22-09-2025) and 8 medicines that are
  legally Schedule H1 (cefixime, ceftriaxone, cefpodoxime, levofloxacin,
  moxifloxacin) fixed. Settings has an owner-only "Update N medicines"
  tile that fixes the live store's medicine documents, with audit entries.
  It has not been tapped yet: ask the owner to do it once.
- `7bc251e`: Smart Scan on the phone is one in-app camera.
  - `smart_camera_native.dart`: `camera` + ML Kit barcode scanning, live
    codes, the photo taken in place, tap-to-focus, torch.
  - Every photo is checked for a code first (`platform/code_reader*`).
  - `classifyCapture` scores real bill-vs-pack markings.
  - Compiles for iOS and Android in CI, but has **not been tried on a real
    phone yet**.
- `catalogue/` + `scripts/catalogue/build_catalogue.py`: official
  schedule/GST tables, salt aliases and an import builder (self-test passes,
  250k rows ≈ 1 min). See `catalogue/README.md`.

**Added 24–25 Oct (committed; pushed only once GitHub access works again):**
- `8b6ea18`: `ScannedCode` decodes the GST e-invoice bill QR, GS1 (with FNC1),
  GS1 Digital Link and labelled Schedule H2 QR. Scans show a summary plus a
  Details sheet. A bill photo with its QR uses the QR's exact header.
  Linking saves the GTIN.
- `d718335`: all 2,45,894 Indian medicines (`assets/catalogue/india.tsv.gz`,
  MIT data, `IndiaCatalogue`, `indiaCatalogueProvider`), in the picker and
  the Details sheet.
- CI: the Windows job installs, opens and uninstalls `MedBills-Setup.exe`
  5 times, with screenshots.
- Receiving mode on the phone: barcode/QR scans go onto the receiving list
  with batch, expiry and MRP (`test/presentation/scan_handling_test.dart`).
- `INSTALL.md`: shop install guide. iPhone uses AltStore auto-refresh,
  because there is no paid Apple account.

**Next, in order:**
1. **Install on the iPhone XR and launch it.**
   - `git pull` → `flutter pub get` → `cd ios && pod install`, then
     `flutter run --release -d <XR>`.
   - Signing: free Apple ID team `Z9MZ6L5GMS`, not committed.
   - **The Flutter SDK lived on the external drive**
     (`/Volumes/External/developer/flutter-3.47.4`). If `flutter` isn't
     found, the drive is unplugged: ask the owner to plug it in, or, if
     there are 10+ GB free, install Flutter 3.47.4 in `~`.
   - Check `df -h ~` first; this Mac has run out of storage before.
2. **Owner tests Smart Scan with real items:**
   - barcode live;
   - QR live;
   - pack photo (right medicine and strength);
   - back of a box → pack;
   - supplier bill → review screen, lines right;
   - shutter stays in-app.

   Fix what fails. Save OCR text of real packs and bills as test fixtures
   (not the photos). Targets: codes 99%, packs 90%+, bill lines 80%+.
3. Owner taps Settings → Update medicines.
4. Windows: owner installs `MedBills-Setup.exe` from the release on the
   shop laptop and makes one test bill.
5. **All Indian medicines:** owner downloads the Kaggle "A-Z Medicine
   Dataset of India" CSV (check its licence). Then follow
   `catalogue/README.md` steps 3–7. Never write the big catalogue to
   Firestore.
6. Optional: on-device text reading on Mac/Windows (macOS Vision,
   Windows.Media.Ocr) so bill photos dropped on the PC are read.

The owner wants: short, plain answers; "only what's needed"; the Windows
app plus the iPhone as scanner working reliably. No Apple Developer account,
so the iPhone app must be re-installed every 7 days.

## Product shape (owner, Oct 2026 — this decides every trade-off)

- **Windows laptop = the main app**: billing counter, stock, purchases,
  reports, printing. The Mac is only standing in for Windows while testing,
  so every feature must behave the same on both. Don't build anything that
  works only on the Mac. Windows has no camera scanning (mobile_scanner
  doesn't support it), so it relies on a USB scanner and the phone.
- **iPhone = mainly the scanner.** Opening the app should go straight to one
  big camera that sends what it sees to the counter. Billing, stock and bills
  on the phone are a convenient extra, not the focus.
- **Smart Scan = ONE camera, no mode buttons.** It decides by itself:
  1. **Barcode / QR / DataMatrix**: decode live from the camera stream, and
     **also from any still photo** (`MobileScannerController.analyzeImage`)
     before any text reading. GS1 DataMatrix and the Schedule H2 QR codes
     (top 300 brands since Aug 2023) carry batch and expiry, so they are the
     most accurate source.
  2. **No code → read the text** and score pack vs supplier bill on real
     signals:
     - Bill: GSTIN, invoice/bill no., several batch numbers,
       Qty/Rate/Amount columns.
     - Pack: one brand, "Mfg/Exp/B.No/MRP … incl. of all taxes", "each
       tablet contains".

     Not the amount of text: a box's back panel is long.
  3. Pack → the bill (or the receiving draft). Bill → saved photo + review
     → stock.
  4. Match against the **full catalogue**, not only medicines in stock. A
     medicine that isn't stocked yet offers "Add to stock".
- **Text reading on Mac and Windows too** (owner: on-device only, no AI
  service): macOS Vision (`VNRecognizeTextRequest`) and Windows
  `Windows.Media.Ocr`, through a small platform channel feeding the same
  `OcrPage`. A bill photo dropped on the PC then gets read like one taken
  on the phone.
- **Accuracy is measured, not assumed.** Keep a real-world test set: about
  20 packs, 5 supplier bills and 10 barcodes/QRs, photographed on the
  iPhone XR. Photos stay out of git; save the OCR text dumps as test
  fixtures. Report the hit rate per kind after every scan change. Targets:
  - codes: 99%
  - pack → right medicine and strength: 90%+
  - bill lines right before any edit: 80%+
- Medicine catalogue: see `catalogue/README.md` (GST 5% + H1 fixes first,
  then the full Indian catalogue).

## ⚠️ The project lives on an external drive now

Mid-session the Mac ran low on storage and the owner moved `~/Developer`
(both the project and the Flutter SDK) to an external volume:
**`/Volumes/External/developer/Medbills`** and
**`/Volumes/External/developer/flutter-3.47.4`**. It's APFS — code signing
works fine there — but:
- **The external drive has to be plugged in** for any of this to work.
- The first build after the move needed a real (if slow) cache rebuild —
  cached SPM/git objects in `build/ios|macos/SourcePackages` had stale
  absolute paths baked in (`~/developer/...` instead of the
  new path). If you ever move the project again, expect the same: either
  `flutter clean` (slow, re-downloads everything) or the faster targeted fix
  — `rm -rf build/macos/SourcePackages build/macos/Build` (or the `ios`
  equivalent) then rebuild, which keeps Dart/pub caches warm.
- **Turn off Spotlight indexing on a freshly-attached external drive**
  before building (`mdutil -i off /Volumes/External`) — it competes hard for
  I/O with Xcode on a USB connection and made one build take over an hour.
- `macos/Runner/Configs/Local.xcconfig` (this Mac's real signing identity,
  gitignored) survived the move fine — filesystem moves aren't git
  operations, so untracked files come along.

## What the owner wants

A pharmacy (medical store, Madhya Pradesh) billing + stock app that works
"perfectly everywhere":
- **Windows laptop / Mac** — big-screen counter app (`.exe` installer for Windows).
- **iPhone (XR now, iPhone 17 for the brother)** — phone app, used in the shop
  **without cables**; installing should be "just press Install".
- All devices share one live store database (Firebase project `medbills-176df`).
- The web page (claude.ai artifact `VjMM6vXGRdGic36XngpUL4`) is only a demo.
- Scanning should be "smart" — one entry point that figures out whether it's
  looking at a barcode, a medicine pack, or a supplier bill, rather than
  making the user pick a mode first. Text reading is on-device only (owner's
  choice: no AI service — not Gemini, not a cloud OCR API — for patient-data
  privacy; this was re-confirmed this session when asked).
- Wireless phone → counter scanning should feel instant and alive: visible
  send/receive confirmation, not a silent write.
- Udhaar (credit sales) is **not used by this store** — hidden by default,
  not deleted.
- The owner follows the blueprint's 12 rules (see README "Rules the code follows").

## State (all done, all pushed)

- App: Flutter 3.47.4, Riverpod, Firebase (Auth + Firestore). 91 widget/unit
  tests pass, `flutter analyze` clean (run `cd scripts && dart pub get` once first).
- Firestore security rules are proven against the emulator, not just read
  through — `firestore_rules_test/` replays every write
  `FirestorePharmacyRepository` makes, as owner / pharmacist / counterStaff,
  plus cross-store isolation, deactivated accounts, and the scan-undo rule
  below — 64/64 pass (`cd firestore_rules_test && npm install && npm test`).

### Smart Scan (this session's main feature work)
- One camera screen replaces the old four separate scan cards (scan into
  bill / read a pack / scan a supplier bill / check a medicine). A barcode
  goes straight to the bill (or the chosen counter); a capture button reads
  anything without a barcode and `lib/domain/services/capture_classifier.dart`
  decides pack vs. supplier bill from the OCR text, so nobody picks a mode
  first.
- **Found and fixed a real parsing bug** using the owner's own supplier bill
  (Bhagwati Pharma Sales) as a test case: the parser only looked for a batch
  code near the expiry date and only read quantities from after it — a
  different (and equally real) bill layout puts the batch right after the
  item name with the price columns in between, which produced **zero lines
  read** on the owner's actual bill. Fixed in `supplier_bill_parser.dart`,
  with the owner's real bill layout now a permanent regression test.
- Phone → counter scanning now animates both ends: the sender shows
  "Sending to `<counter>`…" then a checkmark burst + haptic on confirm (or a
  shake + red on failure), respecting iOS/macOS "Reduce Motion". A slow send
  (2.5 s+) shows "Waiting for internet…" instead of looking stuck — this
  app's writes queue locally and send themselves once back online, so a slow
  send almost always means exactly that. The receiving counter shows each
  scan arriving as an animated card stack, not a plain snackbar.
- **3-second Undo** after every send to a counter. Cancelling updates the
  scanEvent to `cancelled`; the counter reverses exactly what that one scan
  added (`CartNotifier.removeUnits`), even if it already applied it, without
  touching anything added since. Needed a small `firestore.rules` change:
  only the original sender may move a scanEvent to `cancelled`, and may do
  so even after the counter marked it `done`.
- On Mac/Windows (no on-device OCR — ML Kit is phone-only), the capture
  button now offers camera **or** "Choose a file" (same picker Purchases
  already used), so a bill photo already on the computer can be attached
  without a webcam. True OS-level drag-and-drop onto the window was **not**
  added (would need a new `desktop_drop`-style dependency) — still open.

### Udhaar — hidden, not deleted
- A prior commit in this session deleted Udhaar entirely; this was wrong —
  it's now a `udhaarEnabled` flag on `StoreProfile` (Settings → "Udhaar
  accounts", owner-only, **off by default**). The nav tab, payment chip and
  credit-customer picker only appear once turned on; the code and any
  existing customer/ledger data were never removed. This store doesn't use
  it, so it stays off.
- UPI's label was briefly changed to "UPI · Razorpay" earlier this session;
  reverted — nothing is wired to Razorpay, so the label shouldn't suggest it
  is. Real integration would need the owner's Razorpay account/API keys,
  which haven't been requested or provided.

### Inventory
- Each stock batch now shows when it was **received** (not just when it
  expires), and managers see its margin next to the cost. A medicine's own
  detail screen lists its recent sales (units/revenue/cost/profit for
  managers), each tappable to the full invoice — not just the store-wide
  figures in Reports. The Stock nav icon carries a badge with the
  low+out-of-stock count.

### Builds / CI
- Mac app runs for real on this Mac, signed with the owner's free Apple
  Developer team (`Z9MZ6L5GMS`), installed at `/Applications/MedBills.app`.
  (Screen was locked when this session finished verifying it — process was
  confirmed alive and crash-free via `ps`/crash-log check, but **re-open it
  and look** before trusting that further.)
- iPhone XR: rebuilt and reinstalled from the new external-drive path;
  needs the one-time post-install trust tap again (Settings → General → VPN
  & Device Management → Trust) — this was pending when the session ended
  (the phone needed the owner to tap it and the Mac's screen had locked).
  **Check whether that trust tap happened and the app actually opens.**
- GitHub Actions / the `latest-build` release were last confirmed green at
  commit `15488fe` (before this session's Smart Scan/Udhaar-toggle work) —
  **not re-confirmed since**; the branch has moved substantially. Check CI
  on the latest commit before assuming the release download links are
  current.
- `.github/workflows/ios-testflight.yml`: needs `APPLE_TEAM_ID`,
  `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`,
  `APP_STORE_CONNECT_KEY` repo secrets (paid Apple Developer account). Not yet run.
- Live Firestore: `stores/store_primary`, 92 medicines, owner sign-in
  known to the owner only (never write the email or password in
  the repo).

## What the owner asked for that is NOT done yet

A very large combined feature spec arrived mid-session (phrased as lettered
sections A–I). Given everything else already in flight, only part of it
landed — here's the honest split:

- **Done**: the Smart Scan classifier + animations + undo (B/E above),
  hiding Udhaar behind a toggle (G), the desktop file-picker half of C.
  **A** — the phone now remembers its last-used counter across restarts
  (`ScanTargetMemory`, shared_preferences) and shows "Counter offline"
  instead of silently falling back to this device's own bill when that
  remembered counter isn't listening; a "Not delivered" card on the Scan
  tab lists scans no counter picked up within 10 minutes.
  **D** — added a widget test (`test/presentation/scan_queue_test.dart`)
  that proves a remote scan lands on a counter's cart immediately even
  while a quantity-picker dialog is open there — not dropped or delayed.
  Writing it caught two real bugs, now fixed: `_askCounterName` was
  disposing its `TextEditingController` via the dialog's pop future
  (which resolves before the exit transition finishes, while the field
  is still on screen) — it's now its own `StatefulWidget` that disposes
  in its own `dispose()`. And `BillingScreen.dispose()` called
  `ref.read()` to stop an active station, which throws once Riverpod has
  already marked the widget's `ref` disposed — it now reads the repo
  from a field captured when the station started. Per-action
  who/device attribution (`ScanEvent.createdBy/createdByName/
  deviceLabel`, same on `SaleInvoice`/`PurchaseRecord`/`BillScan`/audit
  entries) and the `firestore.rules` role split (counter staff can scan
  and capture bill photos; only owner/pharmacist can receive stock or
  link barcodes) were re-checked and are already correct — no changes
  needed there.
  **B** (remainder) — the phone's Smart Scan now has a Selling/Receiving
  switch (`ScanModeToggle`). Selling is unchanged. Receiving: each
  photographed pack merges into one running draft purchase
  (`receivingDraftProvider`/`ReceivingDraftNotifier`, keyed by medicine +
  batch) instead of going straight onto a customer's bill; "Review &
  receive" saves it as a normal `BillScan` and opens the same
  `BillReviewScreen` a photographed supplier bill uses, so pricing and
  final receipt still need a pharmacist/owner — nothing is stock until
  then. Scope note: only the camera-capture path (pack-label OCR) feeds
  the draft; a plain barcode scan in Receiving mode still behaves as a
  sale, since most Indian OTC packs' barcodes carry no batch/expiry to
  receive against — `Gs1Parser` already reads batch/expiry off the GS1
  DataMatrix ones, so wiring barcode scans into receiving too is a
  reasonable next step, just not done here.
  Also added: a warning (`bill_scan_screen.dart`'s `_receive()`) before
  receiving a bill whose supplier + invoice number already matches an
  existing `PurchaseRecord` from a *different* scan — catches the same
  paper bill being photographed/received twice; the pharmacist can
  still proceed, it's a warning, not a lock.
  `capture_classifier.dart` renamed to the requested
  `smart_scan_classifier.dart`, with its own test file
  (`test/domain/smart_scan_classifier_test.dart`) — there were no
  dedicated tests for it before despite the earlier note here, only
  inline coverage of the other parsers in `scan_parsers_test.dart`.
  **E** (remainder) — the bill list itself now animates: a new line
  (`_CartRowAnimator` in `billing_screen.dart`) fades and slides in on
  its first appearance (its widget key is only ever fresh once, so this
  naturally fires exactly once per line, not on every rebuild); editing
  an existing line's quantity afterwards pulses it with a brief
  highlight instead of silently updating. The Payable total, both on
  the phone's checkout bar and the full checkout panel, now eases to
  its new value (`CountUpAmount` in `widgets/common.dart`) instead of
  jumping. This is on top of the animated arrival toast that already
  existed — that's unchanged.
  **C** (remainder) — a supplier bill photo can now be dragged straight
  onto the Purchases window on Mac/Windows (`desktop_drop` package,
  `SupplierBillDropZone` in `bill_scan_screen.dart`, wrapping
  `purchases_screen.dart`'s body), with a highlighted drop overlay while
  dragging over it and a rejection message for a non-image file. Reuses
  `receiveBillPhoto` exactly as "Choose a file" already did, so it goes
  through the same OCR/review pipeline — only the entry point is new.
  No macOS entitlement changes were needed; drag-and-drop is already
  covered by the existing `com.apple.security.files.user-selected.read-write`
  sandbox entitlement. Does nothing on a phone (no OS drag source to
  drop from there) — `DeviceFeatures.isPhone` gates it off.
  **F** — every one of the 123 Material icon usages across 20 files is now
  a Phosphor icon, one weight ("Regular") throughout, no mixed styles and
  no Apple SF Symbols. Hit a real blocker partway through: the obvious
  package, `phosphor_flutter` (pub.dev's "latest" is still 2.1.0), doesn't
  compile on this Flutter SDK — `PhosphorIconData extends IconData`, and
  Flutter made `IconData` a `final` class, so it fails with "The class
  'IconData' can't be extended outside of its library". `flutter analyze`
  didn't catch this; only `flutter test`'s full compile did — worth
  remembering next time a new dependency is added here. Switched to
  `phosphoricons_flutter` (a maintained fork built for exactly this;
  same `PhosphorIconsRegular.xxx` API, verified every icon name used here
  exists in it before swapping), which compiles clean. Also added
  `visualDensity: VisualDensity.adaptivePlatformDensity` to the theme —
  standard (full touch targets) on phone, denser lists/controls on
  Mac/Windows, with no per-screen changes needed since Material widgets
  read it from the theme automatically. Trimmed the most verbose
  instructional subtitle text on the Scan screen (Smart Scan, USB/Bluetooth
  scanner, the receiving-draft helper) down to the essentials.
  **What's honestly incomplete**: the text trim only covered the Scan
  screen, not an exhaustive pass over every screen's helper/subtitle
  copy. The Mac app couldn't be visually confirmed live in this
  environment (a real `flutter build macos` succeeded, but the launched
  process showed no window here) — the owner did confirm the icons on
  the real iPhone look right (screenshot, Billing screen), which is the
  automated suite plus one real device, not a Mac glance.

  **Bill-reading, post-F**: the owner reported the bill reader
  "isn't understanding what's written" and asked for more medicines,
  a smarter read, and full edit power when a medicine isn't known yet.
  What was already there, confirmed working: an unmatched line already
  gets a clearly-flagged "(not matched)" row with a search field that
  offers "New medicine" (full editor: generic, manufacturer, HSN, GST,
  schedule, pack size) right there, and receiving stock from it works
  the same as any other line. What was actually wrong: a *weak* match —
  the matcher's best guess, but below its own confidence bar, or with a
  close second candidate — was auto-filled as if it were certain, with
  no flag at all. Fixed: only a confident match auto-fills now; anything
  weaker is treated like an unmatched line (same warning styling, guess
  kept as the search starting point) rather than silently shown as
  settled. Catalogue expanded 163 → 210. On Mac (no on-device OCR by the
  owner's own standing choice — no cloud OCR for patient-data privacy),
  the messaging after a bill capture and the empty-lines state used to
  read like something had failed; reworded to lead with what actually
  works there (type the line, search or add new) instead of apologizing
  for a phone not being used.

  **Send bill to a counter ("send to PC")**: the owner flagged that a
  pack photographed on the phone always landed on the phone's own bill
  even when a counter was chosen as the scan target — only raw barcode
  scans respected that choice. Fixed (`_sendOrAddToBill` in
  `scan_billing.dart`, shared by both paths now). Also added: a "Send
  this bill to a counter" button on the phone's Billing app bar
  (desktop icon, phone-only, shown when the cart has lines and a
  counter is online) that sends the *entire* built-up bill — exact
  quantities per line, not one pack at a time — and clears the phone's
  own bill once sent. Needed a new `ScanEvent.units` field (null = one
  pack, as a physical scan always was; set = an exact quantity) and
  `addScannedToBill`'s new `requestedUnits` parameter, capped at what's
  actually free. The owner's stated intent: the phone is mainly a
  capture device (scan, photograph a bill, photograph a pack) and the
  PC is where everything gets finished — this is a step toward that,
  not the whole of it.
- **Not done**:
  - **H** — correctly left undone on purpose (Razorpay/UPI QR, separate
    per-person logins, Excel export/backups) — the owner said to wait.
  - A dedicated picker UI for choosing *which* counter to send the bill
    to when more than one is online exists (a plain list dialog) but
    hasn't been seen live — only exercised by a test with a single
    counter, since only one was ever registered in this session.

## Next steps (in order)

1. **Confirm the iPhone XR actually launched** — the trust tap and launch
   verification were still pending when this session ended.
2. **Re-open the Mac app and look at it** — it was verified alive via the
   process list only; the screen was locked, so nothing was seen on screen.
3. **Live-sync + phone→counter tests** with the real devices, now including
   the new Smart Scan animations and Undo — ask the owner to actually watch
   a scan arrive and try cancelling one within 3 seconds.
4. **Re-confirm GitHub Actions is green** on the current commit (not just
   the older one above) before trusting the release download links.
5. **Windows**: download `MedBills-Setup.exe` from the release once (4) is
   confirmed, install on the brother's laptop, sign in, confirm live sync.
6. **iPhone 17 (brother):** see "Brother's setup" below — unchanged from
   before, still needs the owner's Apple Developer Program purchase.
7. Whichever of the "not done yet" list above the owner still wants —
   confirm priority before starting; it's a lot of further work on top of
   an already long session.
8. Owner tasks: fill store details in Settings (GSTIN, drug licence, address);
   rotate the Firebase service-account key shared in chat in an earlier
   session if that hasn't been done yet.

## Brother's setup (Windows laptop + iPhone 17, no cables)

**Windows laptop:**
1. Open the latest-build release page, download `MedBills-Setup.exe`.
2. Double-click it. If Windows shows "Windows protected your PC" (normal —
   the app isn't bought through the Microsoft Store), click **More info** →
   **Run anyway**.
3. Finish the installer, open MedBills, sign in with the owner-provided
   account.
4. If a sale rung up on another device doesn't show up, check the laptop's
   internet connection — sales need it; stock/bills still display from the
   last sync while offline.

**iPhone 17 (TestFlight, no cable):**
This needs the owner to do two things first — nobody can shortcut this
without paying for a Developer account:
1. Owner enrols in the **Apple Developer Program** (one-time, ~₹8,300/yr) at
   developer.apple.com.
2. Owner (or whoever has repo access) creates an App Store Connect app for
   `com.medbills.nuskhaPms` and adds four GitHub repo secrets:
   `APPLE_TEAM_ID`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`,
   `APP_STORE_CONNECT_KEY` — then runs the "iPhone → TestFlight" GitHub
   Action (Actions tab → that workflow → Run workflow).
3. Once that upload finishes (check App Store Connect → TestFlight), add the
   brother's Apple ID email as a TestFlight tester there.
4. Brother installs the **TestFlight** app from the App Store, accepts the
   email invite, installs MedBills from inside TestFlight — no cable, no
   Xcode, no Developer Mode toggle (that's only for cable/Xcode installs).
5. Sign in with the owner-provided account; everything syncs with the same
   live store as the Mac/Windows/XR.

## Things to keep in mind

- Never fall back to demo data on native apps (`lib/main.dart` shows a
  "could not start" screen instead).
- Never invent stock or sales in the live store; test sales use real invoice
  numbers — cancel with a reason, never delete.
- Drug schedules in `lib/data/repositories/global_catalogue_repository.dart`
  were corrected (PPIs, montelukast, mefenamic, dicyclomine, framycetin = H;
  clonazepam = H1). The pharmacist should still confirm each before first sale.
- `flutter_launcher_icons` writes a wrong key into `ios/Runner.xcodeproj/project.pbxproj`
  (`ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = AppIcon`);
  revert that file after regenerating icons.
- Admin scripts (`scripts/`) need the service-account key by path; never commit it.
- `macos/Runner/Configs/Local.xcconfig` holds this Mac's real signing identity
  and is gitignored on purpose — don't commit it, and don't copy it to
  another machine (each Mac that wants real signing needs its own).
- Do not touch the `users/{uid}` Firebase Auth/Firestore accounts, deploy
  Firestore rules, or request a fresh service-account key without being
  asked — the owner was explicit about this across multiple sessions.
- On a freshly-attached external drive: `mdutil -i off <volume>` before a
  big build, or Spotlight will fight Xcode for I/O.
