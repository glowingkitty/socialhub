# Chat, contact and profile Figma reference

> **Older design record.** [The refined design](refined/README.md) (25 Dec 2026) is binding for web and
> Apple and wins wherever this page says something else. Keep this page only as history.

Source: MySocialHub, file `nKBWFSWbp2shxCYQ8glOk5`. All seven nodes returned full code contexts and inline screenshots (no sparse fallback). Screenshots were visually inspected; full reference code is saved in `.local/ui-design/<node-with-dash>.txt`. The code is React/Tailwind reference only and must be translated into React/TypeScript/CSS.

## Common styling and components

Mobile reference is approximately 390 × 812, white canvas, 35px rounded outer corners. This outer radius is the design presentation; use normal responsive page layout where appropriate. Lexend Deca is primary, bold 700 for titles and names, medium 500 for body. Inter bold 700 is used for navigation labels and some helper text. Black primary text; gray secondary #525252/#606060/#727272/#7d7d7d; cards #e7e7e7; controls #d9d9d9. Standard card width 362px with 14px side margins, radius 23px, shadow 0 4px 2px rgba(0,0,0,.25). Buttons typically shadow 0 4px 4px rgba(0,0,0,.25).

Shared `menu_bar` 2:35: 374 × 78, rounded 80, background #d9d9d9, centered 8px from either side at mobile. People / Posts / Events / Spaces / Chats. Icons respectively 35,35,35,33,35px; labels 12px Inter bold #666. Icon slots x=49,109,169,234,297 relative to bar, y=20 (Spaces y=22); labels y=58. Reference bar y=724 for chats and y=719/718 for profiles, so anchor near viewport bottom in implementation.

Shared `button/more` 217:4516: 48px circle, outer shadow SVG and inner three-dot SVG. Shared `icons/back` 26:586: 24px wrapper and back-chevron SVG at left 22.92%, right 20.83% (actual glyph 13.5 × 24px). Preserve SVG intrinsic dimensions; avoid broad img width/height 100% rules.

## Chats list — 1:163

Top more at (15,10) size48; personal profile 2:196 at (318,7) size67 with circle shadow; share button 2:221 at (266,23), 57 × 35, 24px share glyph inside (15,5).

Heading 156:4242 at x75 y89 width240: “Recent chats from the past week”, 22px Lexend Deca bold. Four `chat_list_item` 126:1821 cards at x14 and y163,266,369,472, each 362 × 93. Avatar slot 67px, left15 within card and vertically centered. Name x94/y14 16px bold; age right13/y14 16px medium; message x94/y39 width255 16px medium #525252. Sample content Nes, 2 min ago, “So when are we going to bouldering then?”.

Second heading 156:4244 x54 y598 width283, same 22px type: “Chats from the last month. Maybe a good idea to followup?”. Further cards y692,795 continue below fold. Filter button 132:2718 at (8,664) size48, filter glyph32 inside. Add-chat button 2:135 at (315,645) size67. Both float above menu. Behaviors inferred from labels: card opens chat, plus starts chat, filter narrows list, personal avatar opens own profile, share opens share profile.

## Chat detail — 156:4250

Shared more (15,10). Translucent white gradient overlays upper149px. Breadcrumb `breadcrump` 169:4697 at (15,71), 90 × 24, text “Chats” 14px bold #606060. `chatpartner` 169:4713 centered at y64, 122 × 33; 33px avatar with shadow; Christopher 14px bold.

`other_user/mobile` 168:4420 incoming bubble is315 ×77 at x15, y21 then142,263,384,505. `user/mobile` 168:4421 outgoing bubble257 ×32 at x118 y104 then225,346,467,588. Both have exported bubble SVGs with tails; outgoing Union is mirrored with scaleX(-1). Body16px medium and timestamp14px medium #525252. Incoming text “How was your weekend? And did you end up going to the meetup? How was it?”, outgoing “Hey there, how are you?”, 21:42. Natural conversation flow should scroll behind the header.

`messageinput` 225:5774 at (2,671),385.601 ×37.7. Side circle backgrounds imgGroup61 attachment left and imgGroup59 microphone right. Central field #d9d9d9 radius16, shadow0 3.2px 3.2px rgba(0,0,0,.25), spans x≈48 to344. Sticker glyph25.6 at x≈264 and camera25.6 at x≈304. Standalone FaSolidMicrophone/GridiconsAttachment are defined in reference but not invoked in Messageinput: exported side circle SVGs already include their visible artwork. Do not double-render those icons. Composer requires input/send behavior; camera, attachment, sticker, microphone actions are implied but no detailed flows supplied.

## Add contact scanner — 13:623

No menu. Close at x331/y22,14px Inter bold. Large587px circle centered top=-98 creates camera area ending y489. Placeholder checkerboard is dynamic scanner preview, not a required checkerboard illustration. Header “Tap via NFC or scan QR code”14px Lexend bold #727272 centered y44. Explanation centered y507,14px Inter bold: “Scan the QR code from SocialHub / or from another social app or”. Search field x31/y559,329 ×46,radius11,#d9d9d9; placeholder16px medium #7d7d7d. “Or” centered y679. Bottom587px circle top720, with “Swipe up / To enter a contact” centered y751,16px Inter bold. Implement upward swipe plus accessible click to manual contact screen; Close dismisses.

## Manual contact — 14:683

No menu. Cancel x320/y22,14px Inter bold. Header circle587px top=-424. Selfie capture170px circle centered x110/y93, camera49px wrapper x171/y153 with actual SVG height36.75; “Capture selfie”14px bold #8b8b8b centered y210. Form x31,width329. Fields y294 Name,348 Home cities,402 Phone number; each46px tall,radius11,#d9d9d9 with16px medium placeholder. “Where did you meet?” group y456,height225, map/media slot y501,height180,radius11. Pin imgGroup41 at (181,548),25 ×51. Location chip x68/y625,255 ×49,radius11, text “xHain Hack & makespace”16px medium black. Then Signal username or phone y689, Whatsapp number y743, duplicate Whatsapp number y797. Preserve first WhatsApp field; duplicate may be an unfinished design copy, not confirmed separate network. Save floats centered y761,174 ×40,radius14,shadow,16px Inter bold #727272; white fade y750–812. Page scroll must allow all fields above save. Save/cancel and capture are interactive; map can be sample location if no real geolocation integration exists.

## Profile variants — 26:487 and 144:1577

Same compact profile design offset vertically119px by marketing banner on26:487. Do not infer auth semantics:144:1577 node is explicitly named view_profile_not_authenticated even though it lacks marketing banner.26:487 includes SocialHub25px bold at(27,20), body12px bold at(27,60), “Stay in touch with people you met. With privacy, encryption & no ads.” and learn-more at y103, Signup106 ×44 at(274,48),radius13.6. People breadcrumb y138.

Bannerless144:1577: People breadcrumb (14,19). Header circle587px top=-420; main avatar170px centered at y82 with shadow. Verified31px badge at(237,208),8px Inter bold. Name glowingkitty25px bold centered y265. Description12px bold centered y315,width245. Actions: Follow12px at x42/y395; We have met168 ×44 at(106,380),radius13.6 with16px bold, shadow; Message12px x300/y395. Horizontal tabs Posts at x170/y459, About me x250/y459, We both have met x364/y460 (partially offscreen: horizontal scroll is implied). No tab underline in screenshot.

Banner variant uses avatar y201,name384,description434,actions499,tabs578,post611. Compact uses post492. Post component210:3611 is362 ×450, x14,radius23,#e7e7e7; avatar47px x9/y10; author16px bold x66/y15; time14px x66/y34; public visibility17 ×16 icon x139/y36 and tiny4px label. Body16px medium x19/y64,width321. Media362 ×226 at y156, may use realistic sample imagery instead of checkerboard. AI icon19px right8/y355; AI generated disclosure14px y388; footer y415. Footer154:2448 width325,height28, heart27 left,comment24 right, count “4”, small comment12, “by”,three20px avatars overlapping, “+1”. In26:487 author is Marco despite profile glowingkitty;144:1577 author glowingkitty. Public sample text is placeholder content. Profile actions need Follow toggle, Message navigation and meeting confirmation; detailed resulting dialogs not supplied.

## Share profile — 3:513

People breadcrumb at (14,22). Background circles587px centered top=-98 and738. QR component150:2319 at(77,71),236 ×288. NFC caption14px bold #727272 at top. QR white panel236 ×236 at local y28,radius15; actual composite graphics local x3/y31,230 ×230. Link label12px bold socialhub.com/#9j3g4 at local y273. QR is EIGHT separate layered SVG assets; retain all layers and their geometry. Full local percent placement is in3-513.txt ShareQr, no redrawing. Layer0 is230px base, layer1 is220px QR grid, layers2/4/6 are61.6px finder frame elements, layers3/5/7 are26.4px finder centers. If a functional dynamic QR is needed, reference QR resolves sample design identity and should remain visual geometry in initial implementation rather than claiming a real user link.

Avatar170px center y397; Verified31px at(237,523); name Marco25px bold centered y589. Three contact sharing buttons imgGroup49/50/51 at x114/172/230,y630,size46, depicting phone, Signal, Instagram in gray circles; assets include circles and icons. “Select what to share”12px bold centered y706. Bottom notification avatar29 at(95,768), “Max says you have met”12px bold x135/y774, “Tap or swipe up to respond”12px bold #818181 y789. Interaction inferred: choose channels to share and open meeting request on tap/swipe; no resulting dialog design supplied.

## Implementation limits

The initial extraction concentrated on mobile screens. The full-board audit also saved desktop list/detail contexts and screenshots, including132:3119,225:4985,15:1555 and156:4008. Desktop master/detail rails now follow those references. Compact layouts follow expanded saved metadata; fresh watch screenshots are unavailable after the Figma tool quota was reached. The user authorized continuing from the saved references. Preserve card hierarchy, circle treatments, typography and icon geometry while using responsive React layout. Replace only data/media placeholders with realistic sample imagery. Keep all static icons/QR exports as local files. Do not use screenshots as runtime assets. Reference bubble SVGs have fixed geometry; when handling longer user-entered messages, choose a layout strategy preserving tail geometry rather than stretching arbitrary text into fixed height.

All89 exported assets downloaded with curl -f -sS -L and verified nonempty. Some exported variables are present in helper definitions not used on the screen; retain downloads, but render only actual component callsites. Asset provenance manifest includes full temporary URLs in .local/ui-design/assets.json. Below are mappings from each context variable to public static path. Root SVG dimensions are metadata only, recorded to prevent accidentally resizing icons.


## Asset mappings

| Screen node | Context variable | Local path | SVG root size |
| --- | --- | --- | --- |
| 1:163 | `imgGroup1` | `/figma/chats-list-group1.svg` | 56 × 56 |
| 1:163 | `imgGroup` | `/figma/chats-list-group.svg` | 30 × 6 |
| 1:163 | `imgAtIconsFilter` | `/figma/chats-list-at-icons-filter.svg` | 32 × 32 |
| 1:163 | `imgEllipse1` | `/figma/chats-list-ellipse1.png` | PNG data image |
| 1:163 | `imgButtonAddChat` | `/figma/chats-list-button-add-chat.svg` | 75 × 75 |
| 1:163 | `imgFluentPeopleCommunity16Filled` | `/figma/chats-list-fluent-people-community16filled.svg` | 35 × 35 |
| 1:163 | `imgFamiconsGlobeOutline` | `/figma/chats-list-famicons-globe-outline.svg` | 35 × 35 |
| 1:163 | `imgBoxiconsCalendarEventFilled` | `/figma/chats-list-boxicons-calendar-event-filled.svg` | 35 × 35 |
| 1:163 | `imgBiChatDotsFill` | `/figma/chats-list-bi-chat-dots-fill.svg` | 35 × 35 |
| 1:163 | `imgElMapMarker` | `/figma/chats-list-el-map-marker.svg` | 33 × 33 |
| 1:163 | `imgClarityShareSolid` | `/figma/chats-list-clarity-share-solid.svg` | 18 × 18 |
| 156:4250 | `imgGroup` | `/figma/chats-detail-group.svg` | 25.6 × 19.2 |
| 156:4250 | `imgGroup1` | `/figma/chats-detail-group1.svg` | 22.6667 × 22.6672 |
| 156:4250 | `imgFaSolidMicrophone` | `/figma/chats-detail-fa-solid-microphone.svg` | 15.2008 × 21.6004 |
| 156:4250 | `imgGridiconsAttachment` | `/figma/chats-detail-gridicons-attachment.svg` | 24 × 24 |
| 156:4250 | `imgGroup61` | `/figma/chats-detail-group61.svg` | 43.2 × 43.2 |
| 156:4250 | `imgGroup59` | `/figma/chats-detail-group59.svg` | 43.2 × 43.2 |
| 156:4250 | `imgGroup2` | `/figma/chats-detail-group2.svg` | 56 × 56 |
| 156:4250 | `imgGroup3` | `/figma/chats-detail-group3.svg` | 30 × 6 |
| 156:4250 | `imgProfileimage` | `/figma/chats-detail-profileimage.png` | PNG data image |
| 156:4250 | `imgWeuiBackFilled` | `/figma/chats-detail-weui-back-filled.svg` | 13.5 × 24 |
| 156:4250 | `imgFluentPeopleCommunity16Filled` | `/figma/chats-detail-fluent-people-community16filled.svg` | 35 × 35 |
| 156:4250 | `imgFamiconsGlobeOutline` | `/figma/chats-detail-famicons-globe-outline.svg` | 35 × 35 |
| 156:4250 | `imgBoxiconsCalendarEventFilled` | `/figma/chats-detail-boxicons-calendar-event-filled.svg` | 35 × 35 |
| 156:4250 | `imgBiChatDotsFill` | `/figma/chats-detail-bi-chat-dots-fill.svg` | 35 × 35 |
| 156:4250 | `imgElMapMarker` | `/figma/chats-detail-el-map-marker.svg` | 33 × 33 |
| 156:4250 | `imgUnion` | `/figma/chats-detail-union.svg` | 257 × 32 |
| 156:4250 | `imgOtherUserMobile` | `/figma/chats-detail-other-user-mobile.svg` | 315 × 77 |
| 13:623 | `imgEllipse5` | `/figma/contact-scan-ellipse5.png` | PNG data image |
| 13:623 | `imgEllipse6` | `/figma/contact-scan-ellipse6.svg` | 587 × 587 |
| 14:683 | `imgGroup` | `/figma/contact-form-group.svg` | 49 × 36.75 |
| 14:683 | `imgRectangle52` | `/figma/contact-form-rectangle52.png` | PNG data image |
| 14:683 | `imgEllipse5` | `/figma/contact-form-ellipse5.svg` | 587 × 587 |
| 14:683 | `imgEllipse4` | `/figma/contact-form-ellipse4.svg` | 178 × 178 |
| 14:683 | `imgGroup41` | `/figma/contact-form-group41.svg` | 25 × 51 |
| 26:487 | `imgFluentPeopleCommunity16Filled` | `/figma/profile-public-fluent-people-community16filled.svg` | 35 × 35 |
| 26:487 | `imgFamiconsGlobeOutline` | `/figma/profile-public-famicons-globe-outline.svg` | 35 × 35 |
| 26:487 | `imgBoxiconsCalendarEventFilled` | `/figma/profile-public-boxicons-calendar-event-filled.svg` | 35 × 35 |
| 26:487 | `imgBiChatDotsFill` | `/figma/profile-public-bi-chat-dots-fill.svg` | 35 × 35 |
| 26:487 | `imgElMapMarker` | `/figma/profile-public-el-map-marker.svg` | 33 × 33 |
| 26:487 | `imgWeuiBackFilled` | `/figma/profile-public-weui-back-filled.svg` | 13.5 × 24 |
| 26:487 | `imgEllipse15` | `/figma/profile-public-ellipse15.png` | PNG data image |
| 26:487 | `imgAntDesignHeartFilled` | `/figma/profile-public-ant-design-heart-filled.svg` | 27 × 27 |
| 26:487 | `imgBxsComment` | `/figma/profile-public-bxs-comment.svg` | 24 × 24 |
| 26:487 | `imgBxsComment1` | `/figma/profile-public-bxs-comment1.svg` | 12 × 12 |
| 26:487 | `imgRectangle36` | `/figma/profile-public-rectangle36.png` | PNG data image |
| 26:487 | `imgRectangle37` | `/figma/profile-public-rectangle37.svg` | 362 × 450 |
| 26:487 | `imgEllipse12` | `/figma/profile-public-ellipse12.svg` | 17 × 16 |
| 26:487 | `imgNrkAiSolid` | `/figma/profile-public-nrk-ai-solid.svg` | 19 × 19 |
| 26:487 | `imgNrkAiSolid1` | `/figma/profile-public-nrk-ai-solid1.svg` | 19.3878 × 19.3878 |
| 26:487 | `imgEllipse16` | `/figma/profile-public-ellipse16.svg` | 17.3469 × 17 |
| 26:487 | `imgEllipse5` | `/figma/profile-public-ellipse5.svg` | 587 × 587 |
| 26:487 | `imgEllipse4` | `/figma/profile-public-ellipse4.svg` | 178 × 178 |
| 26:487 | `imgEllipse6` | `/figma/profile-public-ellipse6.svg` | 39 × 39 |
| 144:1577 | `imgFluentPeopleCommunity16Filled` | `/figma/profile-member-fluent-people-community16filled.svg` | 35 × 35 |
| 144:1577 | `imgFamiconsGlobeOutline` | `/figma/profile-member-famicons-globe-outline.svg` | 35 × 35 |
| 144:1577 | `imgBoxiconsCalendarEventFilled` | `/figma/profile-member-boxicons-calendar-event-filled.svg` | 35 × 35 |
| 144:1577 | `imgBiChatDotsFill` | `/figma/profile-member-bi-chat-dots-fill.svg` | 35 × 35 |
| 144:1577 | `imgElMapMarker` | `/figma/profile-member-el-map-marker.svg` | 33 × 33 |
| 144:1577 | `imgWeuiBackFilled` | `/figma/profile-member-weui-back-filled.svg` | 13.5 × 24 |
| 144:1577 | `imgEllipse15` | `/figma/profile-member-ellipse15.png` | PNG data image |
| 144:1577 | `imgAntDesignHeartFilled` | `/figma/profile-member-ant-design-heart-filled.svg` | 27 × 27 |
| 144:1577 | `imgBxsComment` | `/figma/profile-member-bxs-comment.svg` | 24 × 24 |
| 144:1577 | `imgBxsComment1` | `/figma/profile-member-bxs-comment1.svg` | 12 × 12 |
| 144:1577 | `imgRectangle36` | `/figma/profile-member-rectangle36.png` | PNG data image |
| 144:1577 | `imgRectangle37` | `/figma/profile-member-rectangle37.svg` | 362 × 450 |
| 144:1577 | `imgEllipse12` | `/figma/profile-member-ellipse12.svg` | 17 × 16 |
| 144:1577 | `imgNrkAiSolid` | `/figma/profile-member-nrk-ai-solid.svg` | 19 × 19 |
| 144:1577 | `imgNrkAiSolid1` | `/figma/profile-member-nrk-ai-solid1.svg` | 19.3878 × 19.3878 |
| 144:1577 | `imgEllipse16` | `/figma/profile-member-ellipse16.svg` | 17.3469 × 17 |
| 144:1577 | `imgEllipse5` | `/figma/profile-member-ellipse5.svg` | 587 × 587 |
| 144:1577 | `imgEllipse4` | `/figma/profile-member-ellipse4.svg` | 178 × 178 |
| 144:1577 | `imgEllipse6` | `/figma/profile-member-ellipse6.svg` | 39 × 39 |
| 3:513 | `imgClipPathGroup` | `/figma/profile-share-clip-path-group.svg` | 230 × 230 |
| 3:513 | `imgClipPathGroup1` | `/figma/profile-share-clip-path-group1.svg` | 220 × 219.999 |
| 3:513 | `imgClipPathGroup2` | `/figma/profile-share-clip-path-group2.svg` | 61.6 × 61.6 |
| 3:513 | `imgClipPathGroup3` | `/figma/profile-share-clip-path-group3.svg` | 26.4 × 26.4 |
| 3:513 | `imgClipPathGroup4` | `/figma/profile-share-clip-path-group4.svg` | 61.6 × 61.6 |
| 3:513 | `imgClipPathGroup5` | `/figma/profile-share-clip-path-group5.svg` | 26.4 × 26.4 |
| 3:513 | `imgClipPathGroup6` | `/figma/profile-share-clip-path-group6.svg` | 61.6 × 61.6 |
| 3:513 | `imgClipPathGroup7` | `/figma/profile-share-clip-path-group7.svg` | 26.4 × 26.4 |
| 3:513 | `imgWeuiBackFilled` | `/figma/profile-share-weui-back-filled.svg` | 13.5 × 24 |
| 3:513 | `imgEllipse6` | `/figma/profile-share-ellipse6.svg` | 587 × 587 |
| 3:513 | `imgEllipse4` | `/figma/profile-share-ellipse4.svg` | 178 × 178 |
| 3:513 | `imgEllipse7` | `/figma/profile-share-ellipse7.svg` | 39 × 39 |
| 3:513 | `imgEllipse11` | `/figma/profile-share-ellipse11.svg` | 37 × 37 |
| 3:513 | `imgGroup49` | `/figma/profile-share-group49.svg` | 46 × 46 |
| 3:513 | `imgGroup50` | `/figma/profile-share-group50.svg` | 46 × 46 |
| 3:513 | `imgGroup51` | `/figma/profile-share-group51.svg` | 46 × 46 |
