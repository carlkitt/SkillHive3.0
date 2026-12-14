# SkillHive 2.2: shared prices, max learners and available times

Planned Dec 9, 2026. Waiting for the decisions in §2; each has a default. It builds on slots (Phase 2),
bookings and escrow (Phase 4), Go live (Phase 6) and the feed (2.1).

**It changes the money rules** (BUILD_PLAN §7, rules 5 and 6), but only for times with a shared price.
Per-learner sessions work exactly as they do today.

---

## 1. What it adds

1. **Two ways to price a session.** When creating a session, the tutor picks one:
   - **Per learner** (today's way): every learner pays the same price, e.g. 50 Honey.
   - **Shared price:** one price for each class, e.g. 300 Honey, split between everyone who joins that
     day and time. The more learners join the same time, the less each pays: 1 learner pays 300,
     3 pay 100 each, 10 pay 30 each. A learner who cancels gets all their Honey back, and their seat
     shows as open again.
2. **Max learners per session.** The tutor sets how many learners one class takes, and every time of
   the session uses it. It can't be more than the tutor's level allows (Q13), and an online time holds
   at most 9 (Q14).
3. **Available times.** A tutor saves the days and times they can teach, e.g. "Mon 3:00–4:30 PM, Room
   301" and "Wed 7:00–8:00 PM, online".
   - When creating a session, they tick the times it runs at and pick for how many weeks. SkillHive
     opens a dated time for each.
   - A tutor with no saved times adds them right there, in the same step. They're kept for the next
     session.

---

## 2. Decisions to confirm

Each has a default. Say which to change; otherwise the defaults are built.

| # | Question | Default |
| --- | --- | --- |
| G1 | Someone leaves a shared class. Who covers their part? | **Nobody pays more than they paid when booking.** Booking costs the share with you in the group: the 4th learner of a 300 class pays 75. As more join, the share drops and the difference comes back (G2). If someone leaves, the others pay the new, higher share, but never more than they paid. So the tutor gets the full price, unless someone leaves after later learners joined; then they get a little less (§3: 275 of 300).<br>Alternatives:<br>• **(b) A minimum group.** The tutor also sets a minimum, e.g. 3. Everyone pays 300 ÷ 3 = 100 when booking. A time with fewer than 3 learners at the cancel deadline (24 h before) is cancelled and everyone is refunded. The tutor always gets the full price, but some classes don't run.<br>• **(c) The others top up.** A leaver's part is taken from the others' Honey, even past what they paid. Not recommended: people get charged without warning, and someone with too little Honey would lose their seat.<br>• **(d) SkillHive covers the gap**, as it funds vouchers. Not recommended: two friends could use it to get a cheap private class. |
| G2 | When does the extra Honey come back? | **When the class starts** (the tutor taps Go live). The group is final then, since nobody can join a live class. Each learner gets back what they paid above their final share, and is told. The final shares stay held and go to the tutor at End, as today. Alternative: at End, together with the tutor's pay. That's one money step instead of two, but the Honey comes back only once the class is over. |
| G3 | Vouchers on a shared price | **Allowed.** The voucher comes off your final share (20% off a 60 share takes 12 off), and SkillHive funds it, as today. Alternative: vouchers can't be used on shared prices. |
| G4 | The tutor changes the price after learners joined | **A time keeps the group price it had when its first learner joined.** A new group price applies only to times nobody has joined yet. A per-learner price change applies to new bookings, as today. Switching a session between per learner and shared is refused while any of its upcoming times has learners: "Learners have joined 2 times. Wait until those classes are done, or make a new session." |
| G5 | Max learners | **One number per session**, used for every time. Changing it changes the session's upcoming times too, but never to fewer seats than learners already joined (the error names the time). The app's per-time Seats slider goes away. |
| G6 | How available times repeat | **Weekly.** Each saved time is a day of the week, a start, a length (15 min to 4 h), and online or a room. Ticking it opens that time once a week for the number of weeks picked: 4 by default, up to 12, never more than 90 days ahead. "Add weeks" on the session opens more later. A one-off date ("Exam review, Fri Dec 18") can still be added. Alternative: SkillHive keeps each session open a set number of weeks ahead by itself. |
| G7 | A ticked time is already taken on some dates (another session is taught then) | **Those dates are skipped, and listed with the reason** ("Wed, Dec 23 · 7:00 PM: you teach SQL Basics then"); the rest open. The list shows before anything is saved. Alternative: nothing opens until the clash is fixed. That is today's rule for times added one by one, and it stays for those. |
| G8 | Notifications | Each learner is told when Honey comes back (G2): "6 learners shared Java Fundamentals, so your share is 50. 25 Honey is back in your wallet." Nobody is told each time someone joins or leaves; screens that are open update by themselves. The tutor's "New booking" also gives the group size and the share: "…5 learners now, 60 each." |
| G9 | Learners still on 2.0 or 2.1 | **They can't join a shared-price time.** Booking one says "Update SkillHive to join a shared-price class", and their app already offers the update. Everything else works as before. Tutors on old apps still create per-learner sessions. |
| G10 | When | **Next**, as app 2.2.0 and admin app 1.2.0. The backend is deployed first. Then the 2.2.0 builds are published through the in-app updater. |

---

## 3. How a shared price works

Example: Java Fundamentals, shared price **300 Honey**, max **10 learners**, Mon, Dec 14 at 3:00 PM.

| Learner | Joins | Pays when booking | Final share (4 learners) | Back at the start (G2) |
| --- | --- | --- | --- | --- |
| Ana | 1st | 300 | 75 | 225 |
| Ben | 2nd | 150 | 75 | 75 |
| Carla | 3rd | 100 | 75 | 25 |
| Dan | 4th | 75 | 75 | 0 |

The tutor gets 4 × 75 = **300**.

**If Ana cancels** (a day before, so still more than 24 h ahead):

- Ana gets all 300 back, and her seat shows as open again.
- 3 learners remain, so the share is 100.
  - Ben pays 100 and gets 50 back.
  - Carla pays 100.
  - Dan paid 75, so he pays 75: never more than he paid (G1).
- The tutor gets 275 instead of 300. The time's page shows it before the class: "You get 275".

**The rules:**

1. **Booking costs the share with you in the group:** the group price ÷ the learners so far, you
   included, rounded up to whole Honey. That is the most you'll pay.
2. **Your final share** is the group price ÷ the learners at the start, never more than you paid.
3. **Whole Honey, exact total.** When the price doesn't divide evenly, shares differ by 1 Honey and
   those who joined first pay the extra one: 100 ÷ 3 = 34, 33, 33. When nobody leaves, the tutor gets
   exactly the group price.
4. **Leaving** returns everything you paid and opens your seat. This covers cancelling up to 24 h
   before (unchanged), the tutor declining you, and the tutor cancelling the time.
5. **The lowest share** is the group price ÷ max learners. The group price must be at least the max
   learners, so a share is never below 1 Honey, and at most 10,000.
6. **A time's group price is fixed when its first learner joins** (G4).
7. **A voucher** comes off what you pay when booking, and is worked out again on your final share at
   the start (G3), so you keep its full value.

---

## 4. Screens

### Tutor: a new session in 3 steps

**Step 1, Details:** unchanged (category, title, what learners get, skills, pictures).

**Step 2, Price and group size:**

```
┌───────────────────────────────────────────────┐
│ Step 2 of 3 · Price and group size            │
│                                               │
│ How do learners pay?                          │
│ ┌─────────────────────┐ ┌───────────────────┐ │
│ │ ○ Per learner       │ │ ● Shared price    │ │
│ │ Everyone pays the   │ │ One price for     │ │
│ │ same price.         │ │ each class, split │ │
│ │                     │ │ by who joins.     │ │
│ └─────────────────────┘ └───────────────────┘ │
│                                               │
│ Price for each class        [   300 ] Honey   │
│ Max learners                [ −  10  + ]      │
│ At level 5: up to 10 face to face, 9 online   │
│                                               │
│ What each learner pays                        │
│    1 learner ················ 300             │
│    2 learners ··············· 150             │
│    5 learners ················ 60             │
│   10 learners ················ 30   full      │
│ You get 300 for each class that runs.         │
│                                               │
│ [             Next: times             ]       │
└───────────────────────────────────────────────┘
```

- **Per learner** shows "Price per learner" and the same Max learners field.
- **The table** follows what the tutor types. It always shows 1 and 2 learners, the full class, and
  one size in between.
- **The session is created** when leaving step 2. The pictures upload then, as in 2.1.

**Step 3, Times:**

```
┌───────────────────────────────────────────────┐
│ Step 3 of 3 · Times (Manila time)             │
│                                               │
│ Your available times                          │
│ ☑ Mon · 3:00–4:30 PM · Room 301, CCS Bldg     │
│ ☑ Wed · 7:00–8:00 PM · Online                 │
│ ☐ Sat · 9:00–11:00 AM · Online                │
│ ＋ Add a time                                 │
│                                               │
│ Repeat for  [ 4 weeks ▾ ]   Dec 14 – Jan 6    │
│                                               │
│ Opens 7 times                                 │
│  Mon, Dec 14 · 3:00 PM · 10 seats             │
│  Wed, Dec 16 · 7:00 PM · 9 seats (online)     │
│  … 5 more                                     │
│ Skipped 1                                     │
│  Wed, Dec 23 · 7:00 PM: you teach SQL Basics  │
│                                               │
│ [            Open 7 times            ]        │
│ Add a single date instead                     │
└───────────────────────────────────────────────┘
```

- **No saved times yet:** the step opens on the Add a time form, with "Add the days and times you can
  teach. They're kept for your next sessions too."
- **Add a time:** a day (Mon to Sun), a start, a length (15 min to 4 h), and Online or Face to face
  with where. It is saved to the tutor's available times and ticked, and the list below updates.
  - A time that overlaps another saved time on the same day is refused, naming the other one.
- **Online and max learners.** If max learners is over 9, an online time says "Online classes hold up
  to 9 learners (one video call), so this time gets 9 seats."
- **The list of times** comes from the server, so it is exactly what will open. Nothing is saved
  until Open. It names each skipped date and why (G7).
- **Open N times** opens them all at once and posts the session to the feed, as in 2.1.

### Tutor: Available times

In Your hive, "Available times" lists them by day, each with Edit and Delete, plus Add a time.
Changing or deleting one never changes times that are already open.

### Tutor: Your hive and a time's bookings

- **Each session card** shows its pricing ("Shared · 300 per class · up to 10"). It has two new buttons:
  - **Add weeks** opens step 3 again, with the session's times already ticked.
  - **Price and group size** opens step 2 again, under G4's and G5's rules.
- **A session running out of times** shows "Last time: Jan 6 · Add weeks" when it has less than a
  week left.
- **A shared time's bookings:**

```
Mon, Dec 14 · 3:00 PM · Room 301 · 4 of 10 joined
Shared price 300 · now 75 each · you get 300
 (AL) Ana Lopez        joined 1st        Decline
 (BR) Ben Reyes        joined 2nd        Decline
 (CS) Carla Santos     joined 3rd        Decline
 (DT) Dan Torres       joined 4th        Decline
```

### Learner: session page, checkout and bookings

**Times on a shared session:**

```
Pick a time
○ Mon, Dec 14 · 3:00 PM · Room 301   4 joined · 60 each if you join
○ Wed, Dec 16 · 7:00 PM · Online     Be the first · 300
○ Mon, Dec 21 · 3:00 PM · Room 301   Full · 30 each
```

- **The header price** reads "🍯 300 per class · shared · as low as 30 each".
- **The book button** shows what the picked time costs: "Catch the Skill! 🍯 60".
- **Feed cards and lists** show "🍯 300 shared", and their time rows read like the ones above.

**Checkout sheet:**

```
┌───────────────────────────────────────────────┐
│ Java Fundamentals                             │
│ Mon, Dec 14 · 3:00 PM · Room 301              │
│                                               │
│ Shared price             300 for the class    │
│ With you: 5 learners     60 each              │
│ ───────────────────────────────────────────── │
│ You pay now                            60     │
│ Your balance                          245     │
│ Balance after                         185     │
│                                               │
│ ↓ More learners, smaller share. You get the   │
│   difference back when the class starts.      │
│   10 learners → 30 each.                      │
│ ↑ If someone leaves, you never pay more       │
│   than 60.                                    │
│ Cancel before Sun, Dec 13, 3:00 PM for a      │
│ full refund.                                  │
│                                               │
│ [             Pay 🍯 60             ]         │
│ [ 🧺 Add to HiveCart ]                        │
└───────────────────────────────────────────────┘
```

**My bookings**, for a shared time:

- **Before the class:** "Paid 75 · 6 learners now, 50 each · 25 comes back when the class starts".
- **After the start:** "Shared by 6 · your share 50 · 25 came back".

**HiveCart:** a shared item shows what you'd pay if you booked now, and it updates as people join
or leave. Paying charges the share at that moment. If it went up since you looked, nothing is booked
and the new amount is shown (§7).

---

## 5. Data model

There are no new collections.

| Collection | New fields | Rules |
| --- | --- | --- |
| `sessions` | `pricing` (per_learner or shared; default per_learner); `groupPriceHoney` (shared only); `maxLearners`; `availabilityIds`, the available times it was last opened with, for Add weeks. `priceHoney` keeps one meaning, the per-learner price, and is set only for per-learner sessions. | A shared session needs `groupPriceHoney` from `maxLearners` to 10,000. `maxLearners` runs from 1 to the tutor's face-to-face seat limit. **Existing sessions** get `pricing: per_learner`, and `maxLearners` = the most seats any of their times has (the tutor's online limit when they have none). This runs on start and is safe to repeat; the v1 importer sets both too. |
| `slots` | `groupPriceHoney`, set in the transaction that takes the first seat of a shared session's time (G4) | A time that has it is shared. `capacity` = the session's `maxLearners`, at most 9 online. |
| `bookings` | `share{groupPriceHoney, joinedAs, paidAtJoin, groupSize, backHoney, settledAt}` for shared times; `voucher.percentOff` and `voucher.honeyOff`, a copy of the voucher's terms for working it out again at the start | **At booking:** `priceHoney` is your share then, and `paidHoney` what you paid. **At the start:** `priceHoney`, `discountHoney` and `paidHoney` become the final amounts. Earnings, reports and refunds keep reading the same fields as today. |
| `users` | `tutorProfile.availability[{_id, day (1 = Mon … 7 = Sun), start ("15:00", Manila time), minutes, mode, venue}]` | At most 30 times. Each is 15 min to 4 h long and ends by midnight. No two overlap on the same day. Face to face needs a venue. They change under the tutor's schedule lock, as slots do, so two changes at once can't make an overlap. |
| `honeyTransactions` | type `booking_share_back`: the part of a shared price that comes back at the start | key `booking:<id>:share-back`, so it's paid once |

---

## 6. Money rules (changes to BUILD_PLAN §7)

**Rule 5, booking, for a shared time.** It is still one transaction:

1. Take the seat, as today: only while `bookedCount < capacity` and the time is scheduled and hasn't
   started.
2. If it's the time's first seat, set the time's `groupPriceHoney` from the session.
3. Your share = the group price ÷ `bookedCount` after your seat, rounded up.
4. Take any voucher off the share, debit the rest, and create the booking, held.

Two learners booking at once both write the same time's document, so one transaction waits for the
other. Shares follow the real join order (tested).

**New rule 6a, the start (Go live), for a shared time.** It runs in the same transaction that makes
the time live:

1. Count the held bookings: n. With T the group price, base = T ÷ n rounded down, and r = T − base × n.
   The r earliest joiners have a fair share of base + 1; the rest, base.
2. Each learner's final price = the smaller of their share at booking and their fair share.
3. Work out any voucher again on the final price. Final paid = final price − discount.
4. Credit `booking_share_back` with paid − final paid, when that is above 0.
5. Update the booking's `priceHoney`, `discountHoney`, `paidHoney` and `share`.

A second Go live tap changes nothing: settled bookings are skipped, and each ledger key is unique.

**After the start:**

- **End** pays the tutor each booking's final `priceHoney`, as today.
- **An admin stopping the class with refunds** returns the final paid. With the share already back,
  the learner has had everything returned.
- **Declining** a learner is allowed only before the time goes live. Today the limit is the start
  time, which is up to 15 minutes after Go live.

**Rule 6 is unchanged before the start:** a refund returns everything paid and the voucher, and opens
the seat.

**Always true** (each has a test):

- **The tutor's total.** The final prices add up to at most the group price. They add up to exactly
  the group price unless someone left after later learners joined.
- **The learner's cap.** Nobody's final paid is more than what they paid when booking.
- **The ledger.** The ledger audit is clean after every path.
- **Incoming Honey.** `incomingHoney` counts a shared time at what the tutor will get, not at the sum
  of what learners paid.

---

## 7. API (`/api/v1`)

| Endpoint | Access | Change |
| --- | --- | --- |
| `POST /tutor/sessions` · `PATCH /tutor/sessions/:id` | tutor | Take `pricing`, `priceHoney` (per learner) or `groupPriceHoney` (shared), and `maxLearners`.<br>• A request without them, from a 2.0 or 2.1 app, makes a per-learner session with `maxLearners` = the tutor's online limit.<br>• PATCH: switching pricing while learners are on an upcoming time → 409 `pricing_locked`.<br>• PATCH: `maxLearners` below the learners on a time → 409 `max_below_joined`, naming the time. Otherwise the upcoming times take the new max. |
| `GET /tutor/availability` · `POST /tutor/availability` · `PATCH /tutor/availability/:id` · `DELETE /tutor/availability/:id` | tutor | The tutor's available times. An overlap → 409 `availability_overlap`, naming the other time. A bad day, length or venue → 400. A 31st time → 409 `availability_full`. |
| `POST /tutor/sessions/:id/slots/weekly` `{availabilityIds, weeks, dryRun}` | tutor (own session) | Opens each ticked time once a week for `weeks` (1 to 12).<br>• It starts from the next one at least an hour away, and never goes past 90 days.<br>• Seats = `maxLearners`, at most 9 online.<br>• Dates that clash with the tutor's open times are skipped, and listed with the clashing session.<br>• At most 60 times per request: over that → 400 `too_many_times`, suggesting fewer weeks.<br>• `dryRun: true` returns the same lists and saves nothing.<br>• It posts to the feed and tells followers, as `/slots` does. |
| `POST /tutor/sessions/:id/slots` | tutor | `capacity` becomes optional: by default `maxLearners`, at most 9 online. |
| `GET /categories/:id/sessions` · `GET /search` · `GET /feed` · `GET /sessions/:id` · `GET /sessions/:id/slots` | public or optional sign-in | Sessions add `pricing{mode, groupPriceHoney, maxLearners, lowestShareHoney}`.<br>• `priceHoney` still means what one learner pays. For a shared session, that is the share at its soonest open time (the whole group price when it has none), so 2.0 and 2.1 apps show a true number.<br>• Each shared time adds `share{groupPriceHoney, joined, eachNow, ifYouJoin, lowest}`.<br>• Sorting by price uses what one learner pays now. |
| `GET /bookings/quote` | user | For a shared time, adds `shared{groupPriceHoney, joined, withYou, eachWithYou, lowest}`. `priceHoney` is your share now. |
| `POST /bookings` · `POST /cart/items` · `POST /cart/checkout` | user | A shared time needs `acceptsSharedPrice: true`, which 2.2 apps send. Without it → 409 `update_required`: "Update SkillHive to join a shared-price class." (G9)<br>`expectedPaidHoney` and `expectedTotalHoney` now refuse only a higher amount (409 `price_changed`). A lower one is booked, and the response shows it. |
| `GET /bookings` · `GET /bookings/:id` | user | Shared bookings add `share{groupPriceHoney, joinedAs, groupSize, eachNow, backHoney, settled}`. |
| `GET /tutor/sessions` · `GET /tutor/slots` · `GET /tutor/slots/:id/bookings` · `GET /tutor/summary` | tutor | Sessions add their pricing and `maxLearners`. Shared times add the group size, the share now and `expectedHoney`, what the tutor will get. Bookings show the join order. `incomingHoney` uses `expectedHoney`. |
| `POST /tutor/bookings/:id/decline` | tutor | Only while the time is scheduled, not after Go live. |

**Socket event:** `slot:updated {slotId, joined}` goes to the learners on a shared time, and to its
tutor, when someone joins or leaves. Open screens then show the new share. (`slot:updated` already
carries room changes.)

**Notifications** are sent after the transaction commits, as all others are:

| Type | To | When | Text | Opens |
| --- | --- | --- | --- | --- |
| `booking.share_back` | each learner who gets Honey back | the shared time goes live | "6 learners shared Java Fundamentals, so your share is 50. 25 Honey is back in your wallet." | the booking |
| `booking.new` (changed) | the tutor | a learner joins a shared time | adds "5 learners now, 60 each." | as today |

**Admin app:**

- The ledger shows `booking_share_back` as "Shared price: part back".
- The bookings report adds the pricing and the group size.
- Analytics need no change: they add up `priceHoney`, which holds the final price.

---

## 8. App structure

**New files:**

| File | Holds |
| --- | --- |
| `lib/screens/tutor/session_price_step.dart` | Step 2: the Per learner and Shared price cards, the price, max learners with the level's limits, and the "What each learner pays" table. Also used to edit a session's price later. |
| `lib/screens/tutor/session_times_step.dart` | Step 3 and Add weeks: the ticked available times, the weeks, the server's list with skipped dates, and Open N times |
| `lib/screens/tutor/availability_screen.dart` | Available times, and the Add a time form, which step 3 uses too |
| `lib/widgets/shared_price.dart` | The share line ("4 joined · 60 each if you join"), the share table, and the checkout's shared block |

**Changed files:**

| File | Change |
| --- | --- |
| `lib/models/models.dart` | Pricing, SlotShare, BookingShare, AvailableTime; the new ledger label and notification type |
| `lib/data/providers.dart` | `availabilityProvider` |
| `lib/app/live_events.dart` | `slot:updated` already refreshes the times and bookings; it now also refreshes an open checkout sheet's quote and HiveCart, so a share on screen is never stale |
| `lib/screens/tutor/session_editor_screens.dart` | NewSessionScreen becomes three steps. AddSlotsScreen becomes "Add a single date", without the Seats slider. A time's bookings page shows the group, the share, what the tutor gets and the join order. |
| `lib/screens/tutor/hive_screen.dart` | Pricing on each session; Add weeks; Price and group size; Available times; "Last time: … · Add weeks" |
| `lib/screens/booking/session_screen.dart` | The header price, the time rows and the checkout sheet for shared times. It sends `acceptsSharedPrice`. |
| `lib/screens/booking/bookings_screen.dart` · `booked_screen.dart` · `cart_screen.dart` | The share lines |
| `lib/screens/home/feed.dart` · category and search lists | "🍯 300 shared" and the time rows |
| `lib/screens/notifications_screen.dart` | `booking.share_back` |
| `lib/app/router.dart` | `/hive/availability`, `/hive/session/:id/price`, `/hive/session/:id/weeks` |

**Admin app:** the ledger label in `users_page.dart`, and the bookings report's new columns.

---

## 9. Build order and exit checks

| Step | Work | Exit check |
| --- | --- | --- |
| **S-1 Backend** | the new fields and the start-up backfill; available times; weekly opening with its dry run; pricing and max learners on sessions; shared booking, quote, cart and checkout; the update guard; settling at Go live; declining only before Go live; views, the socket event and notifications; `incomingHoney`; the ledger type. The demo seed gets a shared session with learners. | the tests below; the whole backend check green; the ledger audit clean |
| **S-2 SkillHive app** | everything in §4 and §8 | `flutter analyze` clean; widget tests pass. A run on Windows against `npm run dev:memory`:<br>1. Maria has no available times. She creates a shared session (300 Honey, max 10), adds Mon 3 PM and Wed 7 PM in step 3, and opens 4 weeks.<br>2. Ana, Ben and Carla book the same Monday and pay 300, 150 and 100.<br>3. Carla cancels; her 100 comes back and her seat shows again.<br>4. Maria goes live: Ana gets 150 back and is told; Ben gets nothing back.<br>5. Maria ends the class and earns 300. |
| **S-3 Admin app** | the ledger label and the bookings report's columns | a widget test: the ledger shows the new line with its label |
| **S-4 Release** | app 2.2.0+4 and admin 1.2.0; a `## 2.2.0` section in `CHANGELOG.md`; the builds published only after the backend is deployed | a 2.1.1 install is offered 2.2.0; before updating, booking a shared time shows the update message |

**Backend tests:**

- **Shared price arithmetic.**
  - For group prices from max learners up to 1,000, and every group size up to 20, with nobody leaving:
    the final shares add up to exactly the group price, differ by at most 1, and nobody pays more
    than at booking.
  - Seeded random join and leave orders: nobody ever pays more than at booking, and the tutor gets
    the sum of the final prices.
  - Percent and fixed vouchers are worked out again on the final share. SkillHive funds the
    difference, and the learner never pays more than at booking.
- **Booking.**
  - 10 learners book a 5-seat shared time at once: exactly 5 bookings, paying 300, 150, 100, 75 and
    60 in join order; the other 5 are untouched.
  - The first booking fixes the time's group price; a later price change doesn't touch it.
  - Without `acceptsSharedPrice`, booking, adding to the cart and checkout get 409
    `update_required`. Per-learner times aren't affected.
  - The expected amount: lower books at the lower amount; higher gets 409 and charges nothing.
- **Leaving.**
  - A learner's cancel, a tutor's decline and a tutor cancelling the time each return everything
    paid and open the seat, and change nobody else's Honey.
  - The 24 h cancel window is unchanged.
  - Declining after Go live gets 409.
- **The start.**
  - Go live settles each booking once; a second tap changes nothing.
  - The `booking_share_back` lines and the booking fields are right.
  - End pays the final prices. An admin stop after the start refunds the final paid. Q2 refunds
    everything. Q3 pays the final prices.
  - The ledger audit is clean after each.
- **Available times.**
  - Adding, changing and deleting work.
  - Refused: an overlap on a day, past midnight, too short or too long, a 31st time, and face to
    face without a venue.
  - 5 adds at once never leave an overlap.
- **Weekly opening.**
  - The dry run saves nothing, and lists the same times the real run opens.
  - Clashing dates are skipped and named. 12 weeks and 90 days are the limits, and 61 times are
    refused.
  - Online times get at most 9 seats.
  - Running it again for more weeks skips the times already open.
  - It posts to the feed once, and tells followers as `/slots` does.
- **Sessions.**
  - G4's pricing lock and G5's max-learner rules hold.
  - Requests without the new fields still make per-learner sessions.
  - The start-up backfill is safe to repeat.
- **Views.**
  - The shares are right in the catalog, the feed, the quote, bookings and the tutor's views.
  - Sorting by price uses what one learner pays now.
  - `incomingHoney` uses the expected payout.
- **Access.** The route-table auth test covers every new route.

**App widget tests:**

- **Step 2.** It switches between per learner and shared, and the table follows the price and max
  learners.
- **Step 3.**
  - With no available times, it opens on the Add a time form.
  - Ticking times shows the list with its skipped dates.
  - Open sends the ticked times and the weeks.
- **Booking.** A shared time row shows "4 joined · 60 each if you join". The checkout sheet shows the
  shared block, and paying sends `acceptsSharedPrice`.
- **Afterwards.** A shared booking shows what comes back, and `booking.share_back` opens it.

---

## 10. Risks and limits

- **The first learner pays the whole price up front.** It comes back as others join, at the start,
  and the checkout sheet says so. Still, some learners may wait for others to go first. G1's (b)
  makes the first payment smaller, at the cost of classes that don't run.
- **The tutor can get less than the price** when an early joiner leaves (G1). They see it on the time
  before the class. They can still cancel the time, which refunds everyone, or decline a learner.
- **Go live now moves Honey.** It runs in the same transaction as going live, each line has its own
  key, and the tests above and the ledger audit cover it.
- **Older apps can't join shared times** until they update (G9). There's no forced update, so a few
  learners will meet the message first.
- **Weekly times run out.** Times open only for the weeks picked. Your hive warns when a session has
  less than a week left. G6's alternative opens new weeks by itself.
- **Manila time only.** Available times are Manila clock times. Manila has no daylight saving, so a
  weekly time always lands at the same hour.
- **Not in this plan** (possible later):
  - a minimum group, unless G1 (b) is chosen
  - opening new weeks by itself
  - learners suggesting a time
  - a tutor's available times on their profile
  - shared prices in chat session requests
  - a discount for joining early
