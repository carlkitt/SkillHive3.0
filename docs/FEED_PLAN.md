# SkillHive 2.1: session feed, follows, reactions and session pictures

Planned Dec 8, 2026, after Phase 10. Decisions confirmed the same day: F1, F3, F6 (no comments; reviews
are what shows), F7, F8 (6 pictures) and F9 by name, F2, F4, F5 and F10 as their defaults. Being built.
It builds on the catalog (Phase 2), reviews (Phase 5) and notifications, and changes none of the money rules.

---

## 1. What it adds

1. **A session feed on Home.** Below Featured tutors, sessions appear as posts, newest first, like a
   Facebook news feed. Anyone can scroll it, guests included. It has two tabs: **All** and **Following**.
2. **Following tutors.** A learner follows a tutor. When that tutor posts a new session or opens new
   times, the learner gets a notification and the post appears in Following.
3. **Reactions.** Signed-in users react to a post, Facebook style. Each person has one reaction per
   session and can change or remove it. The card shows the three most-used reactions and the total.
4. **Reviews on the card.** Each card shows the session's rating, its review count and the top review
   (with Helpful). "See all" opens the session page, which already lists every review.
5. **Session pictures.** When creating or editing a session, a tutor can add pictures of what they'll
   teach: notes, the tools, the room. On a feed card they show across the full width, laid out like
   photos in a Facebook post. A tap opens them full screen. The session page shows them too, and
   category and search lists show the first one small.

---

## 2. Decisions to confirm

Each has a default. Say which to change; otherwise the defaults are built.

| # | Question | Default |
| --- | --- | --- |
| F1 | What is a "post"? | A session is posted when its first open time is added ("posted a new session"). When the tutor adds more times later, the same card moves back to the top ("added 3 new times"). There is one card per session, never two, so its reactions and reviews stay together. A session with no times yet isn't in the feed; it still shows in categories and search, as today. |
| F2 | Feed order | Newest post first, by when it was posted or last got new times. There is no ranking formula, so the order is easy to predict and cheap to serve. Following uses the same order, limited to followed tutors. |
| F3 | Which reactions | 👍 Like · ❤️ Love · 😆 Haha · 😮 Wow · 😢 Sad. There is no Angry: criticism belongs in reviews, which only people who attended can write. Tutors can't react to their own sessions. |
| F4 | Who sees what | Reaction counts and follower counts are public, guests included. Who reacted is shown to signed-in users only. Nobody sees a tutor's list of followers, and only you see which tutors you follow. |
| F5 | Notifications | Followers are told about every post, at most once per session every 6 hours, and each follow has its own mute switch. A tutor gets "X started following you" the first time a person follows them, not again on a re-follow. There is no notification per reaction; tutors see the counts in Your hive. |
| F6 | Comments | Not included. Free comments need moderation and reporting; reviews are the comments. |
| F7 | Hiding reviews | Added. The feed puts reviews in front of everyone, so admins can hide and unhide a review, with a reason, and it's audited. A hidden review stops counting in the ratings too. |
| F8 | Pictures per session | Optional, up to 6. The first is the cover. Tutors can add, remove and reorder them at any time. Changing pictures doesn't move the post to the top or notify anyone. A session without pictures shows as a text post. |
| F9 | Checking pictures | Pictures appear as soon as they're uploaded. The picker shows the rules: no ID cards, nobody's face without their permission, nothing you wouldn't show in class. Admins see every new picture in the admin app and can remove one with a reason; it's audited and the tutor is told. The alternative, an admin approving each picture first, would hold back new sessions. |
| F10 | When | Next, before Phase 11, so Phase 11 deploys the finished backend once. It ships as app 2.1.0. The 2.0.0 builds already in `dist/` get it through the in-app updater. |

---

## 3. Home screen

**Phone** (and Windows narrower than 1200 px, where the column is centred at 640 px):

```
┌───────────────────────────────────┐
│ (AL) Hi, Ana!   🍯 245   🧺   🔔   │
│ [ 🔍 Search skills, sessions… ]   │
│ Pick a hive               Search  │
│    ⬡  ⬡  ⬡  ⬡                     │
│      ⬡  ⬡                         │
│ Featured tutors   ◯ ◯ ◯ ◯ →       │
│ ┌──── All ────┬── Following ──┐   │  ← sticks to the top while scrolling
│ ┌───────────────────────────────┐ │
│ │ post card                     │ │
│ └───────────────────────────────┘ │
│ ┌───────────────────────────────┐ │
│ │ post card                     │ │
│ └───────────────────────────────┘ │
│        … more load at the end     │
└───────────────────────────────────┘
```

**Windows 1200 px and wider:** the feed is a 640 px column. On the right is a 300 px rail with Featured
tutors (stacked), Tutors you follow, and the mission bee. The left navigation rail stays as it is.

```
┌────────┬──────────────────────────────┬─────────────────┐
│ nav    │ header · search · hives      │ Featured tutors │
│ rail   │ [ All | Following ]          │ Tutors you      │
│        │ post card                    │ follow          │
│ Honey  │ post card                    │                 │
└────────┴──────────────────────────────┴─────────────────┘
```

**A post card:**

```
┌────────────────────────────────────────────────────┐
│ (MS) Maria Santos · ✓ Following                ⋯   │
│      BS Computer Science · posted a new session    │
│      · 2 h · [<> Programming]                      │
│                                                    │
│ Java Fundamentals                          🍯 95   │
│ Learn variables, loops and classes by building a   │
│ small game. … See more                             │
│ [Java] [OOP] [Beginner]                            │
├────────────────────────────────────────────────────┤
│ ┌───────────────────────┬────────────────────────┐ │  ← pictures, the card's full width
│ │                       │                        │ │    (layouts below)
│ │      picture 1        │       picture 2        │ │
│ │                       │                        │ │
│ └───────────────────────┴────────────────────────┘ │
├────────────────────────────────────────────────────┤
│ ┌────────────────────────────────────────────────┐ │
│ │ 📅 Tue, Dec 9 · 3:00 PM · Online · 4 seats left │ │
│ │ 📅 Thu, Dec 11 · 1:00 PM · Room 204 · 2 left    │ │
│ │ +1 more time                                   │ │
│ └────────────────────────────────────────────────┘ │
│ 👍❤️😮 24                      ★ 4.6 · 5 reviews   │
│ ────────────────────────────────────────────────── │
│     👍 Like          ★ Reviews          📅 Book     │
│ ────────────────────────────────────────────────── │
│ (AL) Ana L. ★★★★★                                  │
│      "Very clear and patient." · Helpful (3)       │
│ See all 5 reviews                                  │
└────────────────────────────────────────────────────┘
```

**What each part does:**

- **Like.** A tap adds a Like or removes your reaction. A long press on a phone, or hovering on Windows,
  opens the picker with all five reactions. The button then shows your reaction, e.g. ❤️ Love.
- **The reaction count** opens "Who reacted", with a tab for each reaction (signed-in users only).
- **A time** opens the same checkout sheet as the session page.
- **Book** opens the session page. **Reviews** opens the session page at its reviews.
- **Follow** is also on the tutor page, next to Start the Buzz, and on the session page.
  "✓ Following" opens a menu: Mute notifications, or Unfollow.
- **Guests** who tap React or Follow get the existing log-in prompt.
- **New posts.** When a followed tutor posts while Home is open, a "New posts ↑" pill appears. A tap
  scrolls up and refreshes.
- **Empty states.**
  - Following with no follows: "Follow tutors to see their sessions here", with Featured tutors and
    their Follow buttons.
  - A card with no open times left: "No open times right now".

**Pictures on a card** are laid out like the photos in a Facebook post:

```
 1 picture          2 pictures          3 pictures          4 pictures       5 or 6 pictures
┌─────────────┐    ┌──────┬──────┐    ┌──────┬──────┐    ┌──────┬──────┐   ┌──────┬──────┐
│             │    │      │      │    │      │  2   │    │  1   │  2   │   │  1   │  2   │
│      1      │    │  1   │  2   │    │  1   ├──────┤    ├──────┼──────┤   ├────┬─┴──┬───┤
│             │    │      │      │    │      │  3   │    │  3   │  4   │   │ 3  │ 4  │ 5 │
└─────────────┘    └──────┴──────┘    └──────┴──────┘    └──────┴──────┘   └────┴────┴───┘
```

- **One picture** keeps its own shape, trimmed to between tall (4:5) and wide (1.91:1), as Facebook
  does. Grid tiles are cropped to fill their space. With 6 pictures, the fifth tile shows "+1".
- **A tap opens the viewer.** It covers the screen at the picture tapped and shows "2 / 4" with the
  session's title and a Book button.
  - Moving between pictures: swipe on a phone, or use the arrow keys on Windows.
  - Zooming: pinch, or the mouse wheel.
  - Closing: back, or Esc.
- **Nothing jumps while loading.** The feed loads a card-sized copy of each picture (about 150 KB),
  never the full one, and only as the card scrolls into view. Until it arrives, its space is already
  the right size and filled with the picture's main colour. The viewer loads the full size.
- **The session page** opens with the pictures as a swipeable strip.
- **Category and search lists** show the cover as a small square beside each session.

**Adding pictures** happens in the session editor's Step 1, Details, and when editing a session later:

```
Pictures (optional, up to 6)            Show what you'll teach
┌────────┐ ┌────────┐ ┌────────┐ ┌ ─ ─ ─ ┐
│ COVER  │ │      ✕ │ │      ✕ │    ＋
│      ✕ │ │        │ │ ◔ 60 % │ │  Add  │
└────────┘ └────────┘ └────────┘ └ ─ ─ ─ ┘
Drag to reorder. The first one is the cover.
No ID cards, nobody's face without their permission, nothing you wouldn't show in class.
```

- **Choosing pictures.** On a phone, Add offers the gallery or the camera. On Windows it opens a file
  dialog.
- **Shrunk before sending, on every platform.** The app makes each picture at most 2048 px on its
  longest side and saves it as a JPEG before upload, so a 6 MB phone photo goes up as about 0.5 MB.
  The server then shrinks it again into its two sizes (§4).
  - The app drops the photo's other data (such as a phone's GPS location) when it re-saves the
    picture.
  - Phones turn an iPhone-style HEIC photo into JPEG while picking. Windows can't read HEIC, so it
    is refused there with a clear message.
- **When they upload.** "Next: open times" creates the session, then uploads the pictures one at a
  time, each with its own progress.
  - A picture that fails shows Retry, and the others still upload.
  - The step moves on once all have finished or failed.
  - The pictures are there before the post appears, since a session is posted only when its first
    time opens (F1).

---

## 4. Data model

There are 2 new collections.

| Collection | Fields | Indexes and rules |
| --- | --- | --- |
| `follows` | follower, tutor, active, notify (default true), followedAt | unique (follower, tutor); (tutor, active, notify) for sending; (follower, active, followedAt −1) for "Following". Unfollowing sets `active: false` and never deletes, so a re-follow doesn't notify the tutor again. |
| `reactions` | session, user, kind (like, love, haha, wow, sad) | unique (session, user): one reaction each; (session, kind, updatedAt −1) for "Who reacted". |

**Changes to existing collections:**

| Collection | New fields | New indexes |
| --- | --- | --- |
| `sessions` | `postedAt`; `post{kind: new_session or new_times, newTimes}`; `followersNotifiedAt`; `reactions{like, love, haha, wow, sad}`; `reactionTotal`; `images[{_id, name, width, height, color, addedAt}]` (at most 6, in display order; the first is the cover) | (active, postedAt −1, _id −1); (tutor, postedAt −1, _id −1); (images.addedAt −1) for the admin's new-pictures list |
| `users` | `tutorProfile.followerCount` | none |
| `reviews` | `hiddenAt`, `hiddenBy`, `hiddenReason`. Every list skips hidden reviews, and hiding or unhiding recounts the session's and the tutor's ratings. | none |

**Counter rules:** the follower count and the reaction counts are copies kept on the session and the
tutor, so the feed never has to count.

- **One transaction.** Each count changes in the same transaction as the follow or reaction it counts.
- **Repeats change nothing.** The update filter makes a repeat a no-op: a follow only flips
  `active: false` to true, and a reaction change reads the old kind from the upsert. Ten taps at once
  give one follow and exact counts (tested).
- **Existing sessions.** On start, a session that has slots but no `postedAt` gets its newest slot's
  creation time. This is safe to repeat, like the default missions. The v1 importer sets it too.

**Pictures** go through the existing upload checks:

- **Accepted files.** JPEG, PNG or WebP, at most 5 MB and 40 million pixels.
- **Re-saved by the server.** Each picture is turned upright from the photo's rotation data, then
  saved as WebP under a new random name. Re-saving drops everything else in the file, including a
  phone's GPS location.
- **Two sizes are kept** under `uploads/sessions/`:
  - `<name>-card.webp`, at most 1080 wide and 2160 tall, for feed cards and lists. The card crops
    to its frame on screen, so the file keeps the whole picture.
  - `<name>-full.webp`, at most 2048 × 2048, for the viewer.
- **What the server notes.** It keeps each picture's width, height and main colour, so the app can
  lay out the space before the picture loads.
- **Six at most, even with uploads at once.** A picture is added only while the session has fewer
  than 6. That check is part of the update itself (`images.5` must not exist), so two uploads at the
  same moment can't make 7.
- **Leftover files are deleted.** If the update is refused, the new files are deleted again, as
  receipts already are. Removing a picture deletes its files after the change is saved.
- **Backups.** The pictures are in the uploads folder, which Phase 11's nightly backup already copies.
  At about 400 KB a picture for both sizes, 1,000 sessions with 6 pictures each is about 2.4 GB.

**Posting** happens inside `createSlots`' transaction:

- **What it sets.** `postedAt = now`, plus `post.kind` (new_session if the session had no slots
  before) and `post.newTimes`.
- **What doesn't post.** Editing a slot, turning a session back on, or changing its pictures.

---

## 5. API (`/api/v1`)

| Endpoint | Access | Does |
| --- | --- | --- |
| `GET /feed?tab=all\|following&cursor=&limit=10` | optional sign-in | Posts, newest first. Each item has:<br>• the session card, with the description cut at 300 characters<br>• the pictures in order, each with its card and full addresses, width, height and main colour<br>• post kind, time and new-times count<br>• the tutor card, with followerCount and `following` (when signed in)<br>• the next 3 open times and how many more there are<br>• reactions: total, top 3 kinds, and `mine`<br>• reviews: average, count, and the top review (most helpful with a comment, else newest)<br>The cursor is (postedAt, id), so new posts never repeat or skip a card while scrolling. Guests get 401 on `following`. |
| `PUT /sessions/:id/reaction` `{kind}` | user | Sets or changes my reaction; returns the counts and `mine` |
| `DELETE /sessions/:id/reaction` | user | Removes my reaction |
| `GET /sessions/:id/reactions?kind=&page=` | user | Who reacted (public user fields only) |
| `PUT /tutors/:id/follow` `{notify?}` | user | Follow. A repeat changes nothing. You can't follow yourself or someone who isn't a tutor. |
| `PATCH /tutors/:id/follow` `{notify}` | user | Mute or unmute |
| `DELETE /tutors/:id/follow` | user | Unfollow |
| `GET /me/following?page=` | user | Tutors I follow, with their mute switch |
| `GET /tutors/:id` · `GET /sessions/:id` | optional sign-in (was public) | Also return followerCount, `following`, the reaction summary with `mine`, and the session's pictures |
| `GET /categories/:id/sessions` · `GET /search` | public | Each session card also has its `cover` (the card-size address of the first picture), or null |
| `POST /tutor/sessions/:id/images` | tutor (own session) | One picture per request (multipart field `image`), so each has its own progress and retry. Returns the picture. 409 `too_many_images` once there are 6. |
| `DELETE /tutor/sessions/:id/images/:imageId` | tutor (own session) | Removes a picture and its files |
| `PUT /tutor/sessions/:id/images/order` `{ids}` | tutor (own session) | Sets the order. The list must be exactly the session's pictures. |
| `GET /files/sessions/:name` | public | The picture file, so guests can see it. It is sent with `Cache-Control: public, max-age=31536000, immutable`, because a name is never reused. |
| `GET /admin/session-images?page=` · `POST /admin/sessions/:id/images/:imageId/remove` `{reason}` (a POST because the admin app's DELETE sends no body) | admin listener | Newest pictures first, with their session and tutor; removing one is audited and the tutor is told (`session.image_removed`) |
| `GET /tutor/sessions` · `GET /tutor/summary` | tutor | Also return reactionTotal per session and the follower count |
| `GET /admin/reviews?session=&tutor=&hidden=&page=` · `POST /admin/reviews/:id/hide` `{reason}` · `POST /admin/reviews/:id/unhide` | admin listener | Review moderation, audited |

**Optional sign-in** is a new route access mode:

- **A valid token** signs the request in.
- **No token** means a guest.
- **A bad or expired token** gets 401, so the app refreshes the token as it does everywhere else.

The route-table auth test learns the new mode.

**Rate limit:** reactions and follows allow 60 changes a minute per user.

**Notifications:** sent after the transaction commits, best effort. `notify()` already sends in chunks of
500 and pushes live to open apps. A phone with the app closed still waits for Q1 (FCM).

| Type | To | When | Text | Opens |
| --- | --- | --- | --- | --- |
| `tutor.posted` | followers with notifications on | slots are added and the session's `followersNotifiedAt` is over 6 h ago | "Maria Santos posted a new session: Java Fundamentals" · "Maria Santos added 3 new times to Java Fundamentals" | the session page |
| `tutor.followed` | the tutor | a person follows them for the first time | "Ana Lim started following you" | Your hive |
| `session.image_removed` | the tutor | an admin removes one of their pictures | "A picture was removed from Java Fundamentals: <reason>" | the session in Your hive |

There are no new socket events. The app shows the New posts pill when a `tutor.posted` notification
arrives.

---

## 6. App structure

**New files:**

| File | Holds |
| --- | --- |
| `lib/models/feed.dart` | FeedItem, FeedPost, ReactionKind (emoji, label, colour), ReactionSummary, FollowState |
| `lib/data/feed.dart` | `FeedController`, one per tab: items, cursor, loading and error; refresh, loadMore, react, follow. `react` updates the card at once and rolls back if the server refuses. `follow` updates every card from that tutor. Also `followingProvider`. |
| `lib/screens/home/feed.dart` | FeedTabs, FeedCard, the open-times box, the review preview, NewPostsPill, empty states |
| `lib/widgets/reactions.dart` | ReactionButton with its picker, the reaction summary row, the Who reacted sheet |
| `lib/widgets/follow_button.dart` | FollowButton: Follow, or ✓ Following with Mute and Unfollow |
| `lib/widgets/pictures.dart` | PictureGrid (the layouts for 1 to 6 pictures), PictureViewer (full screen: swipe, keys, zoom), PictureStrip (session page), and the editor's PicturePicker (add, remove, drag to reorder, progress and Retry) |
| `lib/data/picture_cache.dart` | A disk cache for pictures, keyed by name. Pictures are public, so plain network images work, unlike avatars, which need the access token. Flutter keeps them in memory only, and since a name never changes, a saved copy never goes stale. |
| `lib/screens/profile/following_screen.dart` | Profile → Following: mute and unfollow (`/profile/following`) |

**Changed files:**

| File | Change |
| --- | --- |
| `lib/screens/home/home_screen.dart` | Becomes a scroll view built in pieces (slivers): the header parts, the sticky tabs, then the feed list, which loads more at the end. Adds the wide layout with the right rail. |
| `lib/screens/home/catalog_screens.dart` | The tutor page gets the Follow button and the follower count |
| `lib/screens/booking/session_screen.dart` | Gets the picture strip, the reaction bar and Follow |
| `lib/screens/tutor/session_editor_screens.dart` | Step 1, Details, gets the picture picker, for new sessions and when editing one; uploads after the session is created |
| Category and search lists | The cover as a small square beside each session |
| `lib/screens/notifications_screen.dart` | Icons and destinations for the two new notification types |
| `lib/screens/tutor/hive_screen.dart` | Follower count, and reactions per session |
| Add-slots confirmation | Says "Your 12 followers will be told" |

**Admin app:**

- A Reviews page with Hide and Unhide (a reason is required).
- A Pictures page: a grid of the newest session pictures, each with its session and tutor, and
  Remove (a reason is required).
- The follower count on a user's details.

---

## 7. Build order and exit checks

| Step | Work | Exit check |
| --- | --- | --- |
| **F-1 Backend** | new models and indexes, and the `postedAt` backfill; optional sign-in; follows; reactions; session pictures (both sizes, the public file route, order, removal); `/feed`; posting and notifications in `createSlots`; `tutor.followed`; hiding reviews, removing pictures and their admin routes; rate limits; demo seed sessions get sample pictures | the tests below, plus the whole backend check green |
| **F-2 SkillHive app** | everything in §6 | `flutter analyze` clean; widget tests pass. Run on Windows against `npm run dev:memory`: Maria creates a session with 3 pictures and opens a time; Ana, who follows her, is notified; the post is first in Following, with the 3-picture layout; Ana opens the viewer and steps through with the arrow keys; Ana reacts ❤️ and Maria sees it in Your hive. |
| **F-3 Admin app** | Reviews page, Pictures page, follower count | widget tests: hiding a review and removing a picture each send the reason, and the item leaves the list |
| **F-4 Release** | app 2.1.0+2 and admin 1.1.0; a `## 2.1.0` section in `CHANGELOG.md`; the installers and APK built; published only after the backend is deployed | a 2.0.0 install is offered 2.1.0 and runs it |

**Backend tests:**

- **Follows.**
  - Follow and unfollow are safe to repeat, and 10 follows at once count as one.
  - You can't follow yourself, a non-tutor or a deactivated tutor.
  - A re-follow doesn't notify the tutor again.
- **Reactions.**
  - Switching reactions at once leaves exact counts.
  - You can't react to your own session or to a hidden session.
  - Guests get counts but no `mine`.
- **The feed.**
  - Inactive sessions, tutors and categories never appear.
  - The cursor neither repeats nor skips a card while new posts arrive.
  - Following shows only followed tutors, and guests get 401 on it.
- **Posting.**
  - Posting notifies each follower once.
  - The 6-hour gap holds, and muted follows aren't notified.
- **Pictures.**
  - JPEG, PNG and WebP are accepted; anything else and anything over 5 MB is refused.
  - A photo with GPS data and a rotation flag comes back upright with no location in it.
  - The 7th picture is refused, and two uploads at the same moment on a session with 5 give 6, not 7.
  - Only the session's tutor can add, remove or reorder its pictures, and a reorder must list
    exactly the session's pictures.
  - The public file route serves without sign-in, with the long cache header, and refuses names
    the server didn't make.
  - Removing a picture deletes its files. An admin removal is audited and tells the tutor.
  - The feed, session page and lists return the pictures in order.
- **Reviews.**
  - A hidden review leaves the lists and the averages.
  - Unhiding puts it back.
  - Both are audited.
- **Access.** The route-table auth test covers every new route.

**App widget tests:**

- **Cards.** The feed renders cards and loads more at the end.
- **Reactions.**
  - The picker changes the card at once, and the change rolls back on an error.
  - A guest who taps React gets the log-in prompt.
- **Follows.** Follow updates every card from that tutor.
- **Pictures.**
  - Each count from 0 to 6 gets its layout, with "+1" on the fifth tile when there are 6.
  - A tap opens the viewer at that picture.
  - The editor uploads after the session is created, shows Retry for a failed picture, and moves on
    once every picture has finished or failed.
- **Following tab.** Empty, it suggests tutors.
- **Notifications.** A `tutor.posted` notification opens the session.

---

## 8. Risks and limits

- **Feed speed.** The query walks the posts newest first, drops those whose tutor or category is
  switched off, and stops once the page is full; only then does it join the times, reactions and top
  review, for those cards only. So a page is never short, and the work grows with the page size, not
  with the number of sessions. That is plenty for one school (thousands of sessions). If many posts
  in a row were hidden, it would need visibility copied onto the session.
- **Too many notifications.** The 6-hour gap per session and the per-follow mute switch prevent this.
- **An unsuitable picture can be seen before an admin removes it** (F9). The Pictures page lists new
  ones first, so they're quick to check.
- **A hidden session's pictures can still be opened.** Anyone who already has a picture's address can
  load it. The names are random and can't be guessed, and checking the session on every picture
  request would slow the feed for little gain.
- **Mobile data.** The feed fetches only card-sized pictures, and only for cards on screen. The disk
  cache means a picture is downloaded once.
- **Emoji look different on each system.** Windows and Android draw emoji differently, as they do on
  Facebook. Bundled emoji images would make them look the same everywhere.
- **Old and new versions mix safely.** Everything is added, nothing is changed, so 2.0 apps keep
  working on the new backend. A 2.1 app on a 2.0 backend would show the feed's Retry message, which is
  why 2.1 is published only after the backend is deployed.
- **Not in this plan** (possible later):
  - comments
  - videos on posts
  - share links
  - new reviews as posts of their own
  - a ranked "For you" feed
  - alerts while the app is closed (Q1)
  - missions about following
