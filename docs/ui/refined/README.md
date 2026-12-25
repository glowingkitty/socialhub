# The refined design

**This is the binding design for the web app and the Apple apps** (approved by Marco on 25 Dec 2026).
Where another document says something else, this one wins. The boards are drawn by the scripts in
this folder: 281 boards, every screen for Apple Watch, iPhone, iPad upright and laptop. Names and
texts in them are invented examples. Real pictures and real maps take the place of the drawn ones.

Marco has approved all of it, **Share my profile** included (25 Dec 2026).

## See the boards

```sh
# In E2B: builds the boards and takes a picture of each at its own size
e2b-run --cwd frontend -- node ../docs/ui/refined/shoot.mjs PhPerson PadPersonOpen MacPersonOpen WatchPerson
# → frontend/test-results/refined/boards/<board>.png (no names: all 281 boards)
```

By hand (Python 3.12 or newer, node):

```sh
pip install segno==1.6.6
python3 docs/ui/refined/build.py REPO WORK
# must print: 281 boards 4f224c2a1ce201e770231e568a0c20de3a781ebbf900753acbaff07b47e93c6d
cp docs/ui/refined/preview.py WORK/refined/
python3 WORK/refined/preview.py WORK/pages frontend/node_modules/@fontsource/lexend-deca/files [board …]
```

The pages in `WORK/pages` open in Chrome. Tap, swipe and scroll work there. If the checksum
differs, stop: the design was changed by accident. Read a board's exact sizes, distances and
colours from its HTML in `WORK/refined/`. Never commit drawn boards or pictures of them.

`icons/` holds the 144 icon files the scripts read, frozen on 25 Dec 2026: Lucide 1.96.0 (ISC),
Simple Icons 16.36.0 (CC0), and this app's own navigation and network icons. `icons/own` has what the scripts draw themselves (`CUSTOM` in
`gen.py`: the sticker), for the apps.

## Checked means

**Checked means:** for every board of the area, the real app next to the board, at the same size, on Apple Watch, iPhone, iPad upright and laptop, looked at by you. Same order, same buttons, same icons, same distances, same motion. Note every difference and fix it, or say why it stays. A green test alone is not enough.

## Design rules (all from Marco)

**Everywhere**
- The same building blocks, the same order and the same buttons on every device and every page. Person, event, space and project pages are built the same way.
- Apple Watch, iPhone and iPad upright show one thing at a time. iPad upright puts cards two next to each other. Side by side only on laptop and iPad sideways, and only when something is open: list on the left with the tab bar at its bottom left, the opened thing in a rounded container on the right with only an x. The left side can change section while the right stays open. The laptop map stays on top.
- The bottom tab bar stays visible on every opened page, also in chats. Opened pages have back with the name of the section on the left, share and the own picture on the right. No "…" there.
- Lots of icons, little text. Labels never sit under icon-only buttons; every icon button has a spoken name.
- Headings: round circle with icon, optional small line, title. Used for every section, also Tags, Interests, Description, Links, Made here, Going, Interested.
- Three buttons on an opened page: round icon button, wide main button with icon and text, round icon button. Person: call, Message, how you know each other (heart = close friend, people = met; Remove and Report are in there). Event: interested, Join event, share. Space: navigate with the distance inside, Save, share. Project: like, Comment, share. Own project: edit, Post, share.
- Sections: a row that can be swiped, icon above the text, the open one centred with a line below; the colour moves in the direction of the swipe. Swipe anywhere on the content to change the section. "Both met" is the name for the people both have met.
- Everything that slides up looks the same: picture on top, its colour flowing down into the sheet, title, content, one main button. On iPad and laptop it is a floating card.
- Every card for an event, space or project has the same size and always a picture: its own, then the place's, then one for its type. OpenStreetMap places without a photo get a small coloured map picture with an icon for their type.
- Pills to choose from sit in one row that scrolls sideways, each with an icon. Tags that are only shown wrap over several lines.
- Buttons at the bottom left get small while scrolling and open on tap.
- Keep the existing palette (dark: background #15100d, surface #241b17, raised #35271f, text #fff1e7, quiet text #d4bfb0, lines #4a3a31, accent #f6b18e with #2a1710 on it, accent surface #4a2c20). Social networks are shown in one colour, never in their own. No new colour themes. Keep light mode working with the same structure.

**People and person**
- Home city below the name with a house. The card "You met here in June 2025 / Neighbourhood Garden" with picture and pencil; the same card at the start of a chat.
- About me: ways to reach the person first, as icons, on iPhone four and "+4", which opens the rest below. Then Interests, then Description.
- Filter: a normal menu. Choosing an interest puts it first and orders the others by how well they fit; those that don't fit disappear. Use a fixed list shipped with the app for this, no data about users.
- Search shows results while typing. "Where are you" shows the full map; pull down on the iPhone opens it.

**Posts**
- The post box is at the top of Posts, never a pop-up and never at the bottom. Plus at the top opens the box in place. Plus further down brings the box in from the top as an overlay, and closing it leaves the person where they were.
- In the box: text, plus, microphone, who can see it as three icons switched with one tap (close friends, met, everyone), the place as a small round picture, Post. Everything else is behind plus.
- Only for "everyone" a row with the own other profiles appears, each on or off with one tap. Tapping also shows its username with a link to open it. For the other audiences the row is gone: those posts never leave SocialHub.
- Post cards: like left, comment centred, share right.

**Events, spaces, projects**
- Tags on events, spaces and projects are called "Tags". "Interests" is only for people.
- Event: friends who are going right under the title; the linked space as a card with picture, distance and a small map; without a space a plain map card.
- A space is a physical place run by a community, open to people, where one can drop in regularly. One
  short friendly line says so where a space is created. Types are a fixed list for creating, editing and
  filtering: Makerspace, Community centre, Library, Community café, Repair café, Community garden, Youth
  and culture, Art studio. A stored type outside the list stays and is shown as it is. Places from
  OpenStreetMap keep their own kinds.
- Space: several pictures, opening hours as a small week, a Projects section with everything made there.
- Projects are shown, not joined. Sections: Posts (all posts of the project), About, Comments, Contributors, Events. Follow is a small button beside the names. "Made here" is optional and links an existing space only, never any place from the map.
- Contributors: only people you've met can be picked. They are asked first and appear only after saying yes.
- Comments are visible to everyone who can see the project. People you've met show with their name, others with their public username.
- Create and edit exist for event, space and project; the fields are those of today's forms. From "Where" in an event a missing space can be added.

**Chats and voice**
- A chat starts with the "You met here" card and the app's own encryption wording ("Post-quantum end-to-end encrypted"; the existing keys, also for chats where that isn't true yet). No second picture and name.
- Messages and field in one centred, not too wide column at the bottom.
- Emoji and stickers behind one button. While recording, the words appear live. Voice in posts, chats and comments: the text is there automatically, the audio is optional and one tap on x removes it, the text stays.
- A project mentioned in a chat shows its picture and name; tapping opens the project.

**Share my profile**
- The same page in the same order on every device: switch My code / Scan, the code, the name, the card "You're meeting here", three buttons (add someone without scanning, Share link, the eye: what the other person sees). The eye stands in the same place on My code and Scan. It has no working function yet: leave it out, with the other two in place, until Marco has decided what it does. No light button on Scan. On the Watch the code fills the first screen, the rest is below when scrolling.

## Reading the boards (notes of the lead chat)

- "No … there" is about opened person, event, space and project pages. The approved boards keep "…"
  at the top left of the five sections, on a post card and in the header of an open chat.
- Marco ordered these just before the design (25 Dec 2026), and they stay in the new look: the text of
  a post is shown in full, Post details is a small sheet, and on the iPad the floating buttons sit
  beside the tab bar.
- The new look goes online as soon as it is finished and proven (Marco, 25 Dec 2026). `dev` moves on to
  `main` and production by itself, so everything visible sits behind the switch of the shared base. The
  web switch goes on for everyone once the whole web app is consistent, never half old and half new;
  Apple follows on its own.
- His post box orders of 23 and 24 Dec stay (marking text that is too long, the list of upcoming posts
  and the others), without adding clutter. No board shows them.

## Not in the app yet, needs more than looks

Comments on projects; contributors with asking first (over the encrypted chat, not a list of contacts on the server); project linked to a space, and the space listing its projects; own project posts under the project; opening hours per day with editing (source: OpenStreetMap plus the space's owner); interests ordered by fit; the row of other profiles in the post box. Check first what exists: docs/specs/events-projects.md, place-picker.md, met-default.md, crossposting.md, community-spaces-and-membership.md.

## All screens

- **People**: `Watch2` (208×880), `R2People` (390×844), `PadPeople` (820×1180), `MacPeople` (1440×900)
- **Swipe left or right: play and drag the card**: `R2Swipe` (390×844), `PadSwipe` (820×1180), `MacSwipe` (1440×900)
- **Where are you**: `WWhere` (208×248), `R2WhereB` (390×844), `PadWhere` (820×1180), `MacWhere` (1440×900)
- **Where are you: play and pull down on the iPhone**: `R2Pull` (390×844)
- **Search: results appear while you type**: `WSearch` (208×270), `R2Search` (390×844), `PadSearch` (820×1180), `MacSearch` (1440×900)
- **Filter. Play, then tap interests**: `WFilter` (208×392), `PhFiltPeople` (390×844), `PadFiltPeople` (820×1180), `MacFiltPeople` (1440×900)
- **Filter: art added, the other interests follow**: `PhFiltPeople2` (390×844), `PadFiltPeople2` (820×1180), `MacFiltPeople2` (1440×900)
- **Filter: all interests. Play, then tap**: `PhFiltInterests` (390×844), `PadFiltInterests` (820×1180), `MacFiltInterests` (1440×900)
- **Person open. Play, then swipe or tap the sections**: `WatchPerson` (208×590), `PhPerson` (390×1240), `PadPersonOpen` (820×1180), `MacPersonOpen` (1440×900)
- **Person: About me, after tapping the number**: `SecPhMore` (390×1400)
- **Person: About me**: `SecPhP1` (390×1400), `SecPadP1` (820×1180), `SecMacP1` (1440×900)
- **Person: Both met**: `SecPhP2` (390×1400), `SecPadP2` (820×1180), `SecMacP2` (1440×900)
- **Person: Events**: `SecPhP3` (390×1400), `SecPadP3` (820×1180), `SecMacP3` (1440×900)
- **Person: Projects**: `SecPhP4` (390×1400), `SecPadP4` (820×1180), `SecMacP4` (1440×900)
- **Your projects: plus creates a new one**: `PhMyProj` (390×1160), `PadMyProj` (820×1180), `MacMyProj` (1440×900)
- **Create a project**: `PhProjNew` (390×844), `PadProjNew` (820×1180), `MacProjNew` (1440×900)
- **Create a project: contributors**: `PhProjCon` (390×844), `PadProjCon` (820×1180), `MacProjCon` (1440×900)
- **Create a project: made here**: `PhProjSpace` (390×844), `PadProjSpace` (820×1180), `MacProjSpace` (1440×900)
- **Edit a project**: `PhProjEdit` (390×844), `PadProjEdit` (820×1180), `MacProjEdit` (1440×900)
- **Project open. Play, then swipe or tap the sections**: `WProj` (208×330), `PhProj` (390×1330), `PadProj` (820×1180), `MacProj` (1440×900)
- **Project: About**: `PhProjAbout` (390×1240), `PadProjAbout` (820×1180), `MacProjAbout` (1440×900)
- **Project: Comments**: `PhProjComments` (390×1010), `PadProjComments` (820×1180), `MacProjComments` (1440×900)
- **Project: Contributors**: `PhProjPeople` (390×1090), `PadProjPeople` (820×1180), `MacProjPeople` (1440×900)
- **Project: Events**: `PhProjEvents` (390×950), `PadProjEvents` (820×1180), `MacProjEvents` (1440×900)
- **Voice comment: x removes the audio, the text stays**: `PhProjVoice` (390×1120), `PadProjVoice` (820×1180), `MacProjVoice` (1440×900)
- **After removing the audio**: `PhProjVoice2` (390×1120), `PadProjVoice2` (820×1180), `MacProjVoice2` (1440×900)
- **Your own project**: `PhProjOwn` (390×1330), `PadProjOwn` (820×1180), `MacProjOwn` (1440×900)
- **Mention a project in a chat**: `PhProjChat` (390×844), `PadProjChat` (820×1180), `MacProjChat` (1440×900)
- **Being asked to be a contributor**: `PhProjAsk` (390×844), `PadProjAsk` (820×1180), `MacProjAsk` (1440×900)
- **How you know each other**: `WRel` (208×325), `PopPhRel4` (390×844), `PopPadRel4` (820×1180), `PopMacRel4` (1440×900)
- **Where you met**: `WMet` (208×265), `PopPhMet4` (390×844), `PopPadMet4` (820×1180), `PopMacMet4` (1440×900)
- **Where you met: a place without a photo**: `S4PhPlace` (390×844), `S4PadPlace` (820×1180), `S4MacPlace` (1440×900)
- **The same place on the profile**: `S4PhProf` (390×1240), `S4PadProf` (820×1180), `S4MacProf` (1440×900)
- **Searching for a place: events, spaces and OpenStreetMap**: `S4PhSearch` (390×844), `S4PadSearch` (820×1180), `S4MacSearch` (1440×900)
- **Events**: `Watch4` (208×770), `R2EventsD` (390×1960), `PadEvents` (820×1180), `MacEvents` (1440×900)
- **Filter for events**: `PhFiltEvents` (390×844), `PadFiltEvents` (820×1180), `MacFiltEvents` (1440×900)
- **Create an event**: `PhEvNew` (390×844), `PadEvNew` (820×1180), `MacEvNew` (1440×900)
- **Create an event: when**: `PhEvWhen` (390×844), `PadEvWhen` (820×1180), `MacEvWhen` (1440×900)
- **Create an event: where**: `PhEvWhere` (390×844), `PadEvWhere` (820×1180), `MacEvWhere` (1440×900)
- **Create an event: sign-up**: `PhEvSign` (390×844), `PadEvSign` (820×1180), `MacEvSign` (1440×900)
- **Edit an event**: `PhEvEdit` (390×844), `PadEvEdit` (820×1180), `MacEvEdit` (1440×900)
- **Event open. Play, then swipe or tap the sections**: `Watch5` (208×330), `PhEvA` (390×1110), `PadEvA` (820×1180), `MacEvA` (1440×900)
- **Event: People**: `SecPhE1` (390×1400), `SecPadE1` (820×1180), `SecMacE1` (1440×900)
- **Event: Place**: `SecPhE2` (390×1400), `SecPadE2` (820×1180), `SecMacE2` (1440×900)
- **Event: Pictures**: `SecPhE3` (390×1400), `SecPadE3` (820×1180), `SecMacE3` (1440×900)
- **Event: More events**: `SecPhE4` (390×1400), `SecPadE4` (820×1180), `SecMacE4` (1440×900)
- **Event open, with a wide picture**: `PhEvW` (390×1070), `PadEvW` (820×1180), `MacEvW` (1440×900)
- **Event at a place without a photo**: `S4PhEvent` (390×1130), `S4PadEvent` (820×1180), `S4MacEvent` (1440×900)
- **Check in**: `WCheckin` (208×248), `S4PhCheckin` (390×844), `S4PadCheckin` (820×1180), `S4MacCheckin` (1440×900)
- **Spaces**: `WatchSpaces` (208×820), `R2Spaces` (390×1640), `PadSpaces` (820×1180), `MacSpaces` (1440×900)
- **Filter for spaces**: `PhFiltSpaces` (390×844), `PadFiltSpaces` (820×1180), `MacFiltSpaces` (1440×900)
- **Create a space**: `PhSpNew` (390×844), `PadSpNew` (820×1180), `MacSpNew` (1440×900)
- **Create a space: opening hours**: `PhSpHours` (390×844), `PadSpHours` (820×1180), `MacSpHours` (1440×900)
- **Edit a space**: `PhSpEdit` (390×844), `PadSpEdit` (820×1180), `MacSpEdit` (1440×900)
- **Space open. Play, then swipe or tap the sections**: `WatchSpace` (208×390), `PhSpA` (390×1290), `PadSpA` (820×1180), `MacSpA` (1440×900)
- **Space: About**: `SecPhS1` (390×1400), `SecPadS1` (820×1180), `SecMacS1` (1440×900)
- **Space: Projects**: `SecPhS2` (390×1400), `SecPadS2` (820×1180), `SecMacS2` (1440×900)
- **Space: People**: `SecPhS3` (390×1400), `SecPadS3` (820×1180), `SecMacS3` (1440×900)
- **Space: Pictures**: `SecPhS4` (390×1400), `SecPadS4` (820×1180), `SecMacS4` (1440×900)
- **Space: Communities**: `SecPhS5` (390×1400), `SecPadS5` (820×1180), `SecMacS5` (1440×900)
- **Navigate**: `WNav` (208×255), `S4PhNavigate` (390×844), `S4PadNavigate` (820×1180), `S4MacNavigate` (1440×900)
- **Posts**: `Watch3` (208×580), `R2PostsB` (390×844), `PadPosts` (820×1180), `MacPosts` (1440×900)
- **Plus button: play, press plus at the top, then scroll and press it again**: `PhPlay` (390×844), `PadPlay` (820×1180), `MacPlay` (1440×900)
- **Plus at the top: the box opens in place**: `WWrite` (208×248), `PhTop` (390×844), `PadTop` (820×1180), `MacTop` (1440×900)
- **Plus further down: the box comes in from the top, your place stays**: `PhOver` (390×844), `PadOver` (820×1180), `MacOver` (1440×900)
- **Writing a post: who can see it with one tap, place as a picture**: `PhWrite` (390×844), `PadWrite` (820×1180), `MacWrite` (1440×900)
- **Public post: play, tap your profiles on or off, and switch who can see it**: `PhPub` (390×844), `PadPub` (820×1180), `MacPub` (1440×900)
- **Writing a post: tap on plus**: `PhPlus` (390×844), `PadPlus` (820×1180), `MacPlus` (1440×900)
- **Who can see it**: `WWho` (208×260), `S4PhAudience` (390×844), `S4PadAudience` (820×1180), `S4MacAudience` (1440×900)
- **Post later**: `S4PhLater` (390×844), `S4PadLater` (820×1180), `S4MacLater` (1440×900)
- **Poll**: `S4PhPoll` (390×844), `S4PadPoll` (820×1180), `S4MacPoll` (1440×900)
- **Post open**: `WatchPost` (208×640), `PhPost` (390×844), `PadPost` (820×1180), `MacPost` (1440×900)
- **Post open, with comments**: `PhComments` (390×844), `PadComments` (820×1180), `MacComments` (1440×900)
- **Chats**: `Watch6` (208×560), `R2ChatsC` (390×844), `PadChatsList` (820×1180), `MacChatsList` (1440×900)
- **Chat open**: `Watch7` (208×248), `PhChat` (390×844), `PadChats` (820×1180), `MacChats` (1440×900)
- **Emoji**: `Watch7e` (208×300), `R2Emoji` (390×844), `PadEmoji` (820×1180), `MacEmoji` (1440×900)
- **Stickers**: `Watch7b` (208×300), `R2Stickers` (390×844), `PadStickers` (820×1180), `MacStickers` (1440×900)
- **Recording: the words appear while you speak**: `Watch7a` (208×248), `PhRec` (390×844), `PadRec` (820×1180), `MacRec` (1440×900)
- **Invite people**: `S4PhInvite` (390×844), `S4PadInvite` (820×1180), `S4MacInvite` (1440×900)
- **Share my profile**: `Watch8` (208×440), `R2Connect` (390×844), `PadConnect` (820×1180), `MacConnect` (1440×900)
- **Share my profile: scan**: `PhScan` (390×844), `PadScan` (820×1180), `MacScan` (1440×900)
- **Share my profile: add someone without scanning**: `PhAddNo` (390×844), `PadAddNo` (820×1180), `MacAddNo` (1440×900)
- **Settings**: `WSettings` (208×350), `R2Settings` (390×1180), `PadSettings` (820×1220), `MacSettings` (1440×900)
- **Privacy with recording mode**: `R2Privacy` (390×844), `PadPrivacy` (820×1180)
- **Gift for the first 100**: `S4PhGift` (390×844), `S4PadGift` (820×1180), `S4MacGift` (1440×900)
- **Buttons get smaller while you scroll: play and scroll**: `R2Scroll` (390×844)
- **Apple Watch: the buttons behind the tab button**: `Watch1` (208×248)
- **Laptop: change the section while something stays open**: `MacPostsPerson` (1440×900)
- **Laptop: Events with a chat open**: `MacEventsChat` (1440×900)
- **Pictures when there is none**: `R2Fallback` (1320×492), `PlaceKinds` (1000×736)
