# SkillHive changelog

What changed in each version of the app, newest first. `tool\build-installer.ps1 -Publish`
reads the section for the version in pubspec.yaml, and the app shows it on its update card,
each line under its own banner: NEW, CHANGED, FIXED or REMOVED.

One line per change:

    - <kind> | <where> | <what changed>

- **kind:** new, changed, fixed or removed (feature, added, change, modified, fix, removal and
  remove also work).
- **where:** the screen it lands on (Wallet, HiveChat, Settings), or `-` for the whole app. Up
  to 40 characters.
- **what changed:** one sentence for the people using the app. Up to 240 characters.

A publish stops on a line it can't read, so nothing is left off the card unnoticed.

## 2.6.0

- new | Session | The session page has a new look: its photos, the title with New, how it’s held, how long and the seats left, then reactions, the tutor with Message and Follow, its topics, what it’s about and its reviews.
- new | Session | Each open time is now a topic with its own title, what it covers and its own price. Pick the topic you want, then Catch the Skill!
- new | Session | Booking sits in a dark bar at the bottom on phones, and in a panel beside the page on a computer: the topic’s price, your Honey before and after, Request a topic and Catch the Skill!
- new | Session | A topic you’ve booked says You’re in!, with View in Bookings and Cancel right there, and Join now once the tutor is live.
- changed | New session | Tutors set a price for each topic instead of one price for the whole session, since some topics cost more than others.
- changed | New session | The second step is now Topics: give each one a title, what it covers and its price, along with its time and seats.
- changed | Home | Session cards show the cheapest topic’s price, with “from” when a session’s topics cost different amounts.

## 2.5.0

- new | Bookings | Bookings has a new look: your next session sits on top with a countdown to it, and the ones after it come under Later on. Switch between Upcoming and Past, each with how many.
- new | Bookings | Each booking shows the session’s picture and hive, what it’s about, when and where, the price and the seats, with Message, Add to calendar and Cancel. Cancel asks on the card first.
- new | Bookings | Rate a past session by tapping its stars, or book it again with Book again.
- new | Bookings | On a computer, a month calendar beside your bookings marks the days you have a session and the days you went.
- changed | - | On phones, the bar at the bottom has Bookings, Ranks, Home in a honey hexagon in the middle, HiveChat, and Profile with your photo. Missions are on Home.
- changed | Home | Home has a new look: a welcome card with your level and XP, your streak and missions side by side, the hives on hexagon tiles, and Queen bees with their crowns.
- changed | Home | Each session on the feed has a cover with its hive, price, time and rating, then its next open time with the seats left. A session without photos gets a cover in its hive’s colours.
- changed | Home | Tutors open Your hive from the button on the welcome card.
- fixed | Home | See all reaches the right edge again, and the time on a session’s cover is no longer cut off.

## 2.4.0

- new | Leaderboard | The leaderboard has a new look: this month’s top three stand on a podium, and everyone after them has a bar showing how close they are to the top.
- new | Leaderboard | Switch between Students and Tutors, and rank tutors by Most sessions or Top rated.
- new | Leaderboard | Pick a college to see only its bees, or All colleges for everyone.
- new | Leaderboard | Every month is a season, and the board shows how long this one has left.
- changed | Leaderboard | The Hall of Fame now honours past seasons: each month’s top student and top tutor.
- new | Leaderboard | Your place stays at the bottom of the screen, with what it takes to pass the bee ahead of you, and Do a mission to earn more.

## 2.3.0

- new | Wallet | The Honey wallet has a new look: your Honey fills a honey jar, the GCash packs sit side by side, and Recent activity shows what came in and what went out.
- new | Wallet | Switch Recent activity between All, In and Out, with how much came in and went out altogether.
- changed | Wallet | After you pay, the wallet waits for GCash and shows the Honey added, without leaving the page. Closed GCash too soon? Open it again, or choose another amount.
- new | Wallet | Tutors can start a cash-out from the wallet: Cash out sits right under the Honey that’s ready to cash out.
- new | Log in | Log in has a new look: honey dripping over a warm night sky, a hive with a bee circling it, and the form on a glass card (a sheet on phones).
- new | Log in | Forgot password? tells you how to get back in: a SkillHive admin resets it, you log in with the temporary password, then choose a new one.
- changed | HiveChat | Session requests have a new card: the topic and the time asked for, Accept and Decline for the tutor, and how the request was answered.
- new | HiveChat | A chat’s details show your sessions together: the sessions you’ve booked with that tutor and the ones you’ve asked them for.
- new | HiveChat | No sessions with a tutor yet? Invite to a session, in the chat’s details, sends them a session request.
- changed | Session | Tutors can no longer react to their own sessions, on the feed or on the session page.

## 2.2.0

- new | Home | Home has a new look: a honey bar with search, your Honey, the cart and alerts, a welcome card with your level and the XP left to the next one, and Queen bees, the featured tutors.
- new | Home | Your streak shows how many days in a row you’ve opened SkillHive, and which days of this week you came.
- new | Profile | Profile has a new look: your photo on a dark card, and your level on a honey bar with the XP to the next one, your points and your sessions.
- changed | Profile | Your wallet, bookings, following, shop and inventory are one tap from Profile. Your referral code is a ticket you can copy, and your missions are there to claim.
- changed | Home | Missions open in a sheet with Today and This week, each with its progress and reward. Claim a reward with one tap, then spend your points in the shop.
- changed | - | On phones, the bar at the bottom has Bookings, Missions, Home, HiveChat and Ranks. Your profile is your picture at the top of Home.
- changed | - | On a computer, the places sit in a dark sidebar, and your missions, Queen bees and the tutors you follow sit beside the feed.
- changed | Home | The feed is now Fresh from the hive, and Following is now Your swarm: follow a tutor to add them to it.
- changed | Your hive | Your hive has the new honey bar too, with Learn and Your hive to switch between learning and teaching.
- fixed | - | Session pictures show again. In 2.1.0 every picture stayed a plain colour, on the feed, the session page and in lists.

## 2.1.1

- fixed | - | Session pictures show again. In 2.1.0 every picture stayed a plain colour, on the feed, the session page and in lists.

## 2.1.0

- new | Home | Home is now a feed of sessions, newest first, with each one’s pictures, open times and best review. Book a time straight from the feed.
- new | Home | Follow a tutor to see their sessions in the Following tab, and to be told when they post a new session or open new times.
- new | Home | React to a session with Like, Love, Haha, Wow or Sad, and see who reacted.
- new | New session | Tutors can add up to 6 pictures to a session. SkillHive makes each one smaller before sending it, so uploads are quick.
- new | Session | Tap a picture to see it full screen, and step through the rest with the arrows.
- new | Profile | Following lists the tutors you follow. Turn their alerts off, or unfollow, from there.
- changed | Your hive | Your hive shows how many people follow you and the reactions on each of your sessions.

## 2.0.0

- new | - | SkillHive updates itself: when a newer version is out, a card offers it, and Install now downloads and installs it.
- new | Settings | About shows which version you have and checks for a newer one.
- changed | - | SkillHive has its own icon on your home screen, and the Home tab wears the SkillHive logo.
