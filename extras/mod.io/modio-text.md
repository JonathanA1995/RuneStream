# RuneStream: mod.io listing text

Copy each part into the matching mod.io field. Gold-bracket placeholders like [contact email] must be filled in before submitting.

---

## Name
RuneStream

## Summary (164 characters)
Watch Twitch and YouTube chat inside RS3 and get pinged when streamers go live. Streamers can show their loadout on Twitch, sell Bit events, and add an OBS overlay.

---

## Description (paste everything below this line)

**RuneStream brings your stream into RuneScape 3, and your RuneScape 3 character onto your stream.**

### For everyone: chat and go-live alerts
- Follow any Twitch or YouTube channel from the RuneStream side panel
- Get an in-game alert when a channel goes live
- Read its chat in a window you can move and resize, without alt-tabbing
- Chat supports bold, italics, underline, strikethrough, code, spoilers, emotes and badges
- Streamers can request their channel's emotes and badges on the website

### For Twitch streamers: the loadout extension
Viewers click the stones beside your stream to see your character, updated live as you play:
- **Inventory:** all 28 slots with stack counts, plus your money pouch
- **Gear:** worn equipment in the in-game layout, with total weight
- **Skills:** every level, plus total level, combat level and quest points
- **Quests:** completed, in progress and not started

**Bit events** let viewers spend Bits on effects in your game, like a death sound, a blackout, a mystery colour tint, a low-health warning or a fake low-HP scare. You choose which effects are on, their price and their cooldown, and can pause them all for risky content.

**Overhead text alerts** make your character say a message when someone follows, subscribes, gifts subs, raids or cheers, with your own wording, for example "Thanks {name} for the raid!".

### For OBS streamers: your own overlay
The plugin serves your in-game info as a page you add to OBS as a Browser Source. Style it with your own CSS or HTML so it matches your scenes. Works on any platform, YouTube included.

### Setup
1. Install RuneStream [describe how players install it in-game].
2. Add channels in the side panel. That's all you need for chat and alerts.
3. Streamers: add the RuneStream extension on Twitch, copy the token from its settings page, and paste it into the plugin settings. For OBS, copy the overlay URL from the side panel into a Browser Source.

Full guide and screenshots: [website URL]

---

### Email
The contact email address for this plugin is [contact email].

### Feedback and collaboration
Feedback for this plugin should be submitted to the plugin's channel in the RuneScape Plugin Portal discord here: [link to Discord channel]. Anyone wishing to collaborate on this plugin should likewise discuss this in that discord channel, or contact the email address given above.

### EULA
This Plugin uses software licensed by Jagex to the developer under the terms of the Jagex End User Licence Agreement (EULA) found at https://legal.jagex.com/docs/terms/eula (and all terms incorporated into it by reference). The development and any use of the Plugin is at all times subject to the Jagex EULA.

### Permissions

#### HttpAccess
This plugin requests the HttpAccess permission for [list every URL: Twitch API, YouTube API, your RuneStream server]. This permission is used to check whether followed channels are live and to load their chat. If the streamer features are turned on, it is also used to send the player's character name, worn equipment, inventory, money pouch, skills and quest progress to [RuneStream server URL], where they are shown to the streamer's viewers, and to receive Bit events and overhead text alerts from that server.

#### trackingAccess
[Remove this section if the plugin doesn't use trackingAccess.] This plugin requests the trackingAccess permission. This permission is used to access a unique identifier for the player so that settings of this plugin are saved on a per-character basis.

#### [Add a section for any other permission the plugin requests, for example one used to show overhead text or play sounds.]

#### Combine permissions
HttpAccess is used on its own. trackingAccess information is not involved in http transfer.

### Data Protection
This plugin uses the following information: the Twitch and YouTube channels the player follows; if the streamer features are on, the player's character name, worn equipment, inventory, money pouch, skills and quest progress; and the token the streamer pastes into the plugin settings.

This information is transmitted to [RuneStream server URL] that is in [the UK, EU, EEA or a country that has full or relevant partial UK adequacy status as specified by http://developer.runescape.com/submission/adequacy.html — if not, use the case 3 wording from the template]. The developer's privacy notice is available at [website URL]/#legal.

This endpoint secures the data by [security methods, e.g. HTTPS only and per-streamer access tokens]. The information can be accessed by [who can access it and how, e.g. the streamer's viewers through the Twitch extension or OBS overlay]. All data rights requests should be submitted to this email address given above.

Game information is not stored by the plugin between sessions. Plugin settings are stored within the plugin between sessions.

---

## Tags (suggestions)
Streaming, Twitch, YouTube, Chat, Overlay, Utility

## Media
- Logo / listing image: modio-listing-1920x1080.png
- Gallery: gallery/gallery-01-chat.png to gallery-06-bit-events.png (1920×1080)
- Video: RuneStream-promo.mp4 (27 seconds, 1920×1080, no sound). mod.io takes videos as YouTube links, so upload it to YouTube first.
