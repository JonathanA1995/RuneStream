# RuneStream: mod.io listing text

Copy each part into the matching mod.io field.

---

## Name
RuneStream

## Summary (164 characters)
Watch Twitch and YouTube chat inside RS3 and get pinged when streamers go live. Streamers can show their loadout on Twitch and sell Bit events. OBS overlay coming soon.

---

## Description (paste everything below this line)

**RuneStream brings your stream into RuneScape 3, and your RuneScape 3 character onto your stream.**

### For everyone: chat and go-live alerts
- Follow any Twitch or YouTube channel from the RuneStream side panel
- Get an in-game alert when a channel goes live
- Read its chat in a window you can move and resize, without alt-tabbing
- Chat supports bold, italics, underline, strikethrough, code, spoilers, emotes and badges
- Anyone can request a channel's emotes and badges on the website

### For Twitch streamers: the loadout extension
Viewers click the stones beside your stream to see your character, updated live as you play:
- **Inventory:** all 28 slots with stack counts, plus your money pouch
- **Gear:** worn equipment in the in-game layout, with total weight
- **Skills:** every level, plus total level, combat level and quest points
- **Quests:** completed, in progress and not started

**Bit events** let viewers spend Bits on effects in your game, like a death sound, a blackout, a mystery colour tint, a low-health warning or a fake low-HP scare. You choose which effects are on, their price and their cooldown, and can pause them all for risky content.

**Overhead text alerts** make your character say a message when someone follows, subscribes, gifts subs, raids or cheers, with your own wording, for example "Thanks {name} for the raid!".

### Coming soon: your own overlay in OBS
The plan: the plugin serves your in-game info as a page you add to OBS as a Browser Source, styleable with your own CSS or HTML so it matches your scenes. Not built yet - the Twitch extension above is ready today.

### Setup
1. Install RuneStream from the Plugin Hub.
2. Add channels in the side panel. That's all you need for chat and alerts.
3. Streamers: add the RuneStream extension on Twitch, copy the token from its settings page, and paste it into the plugin settings.

Full guide and screenshots: https://runestream.net

---

### Email
The contact email address for this plugin is info@runestream.net.

### Feedback and collaboration
Feedback for this plugin should be submitted to the plugin's channel in the RuneScape Plugin Portal discord here: https://discord.gg/a28qpfy8ju. Anyone wishing to collaborate on this plugin should likewise discuss this in that discord channel, or contact the email address given above.

### EULA
This Plugin uses software licensed by Jagex to the developer under the terms of the Jagex End User Licence Agreement (EULA) found at https://legal.jagex.com/docs/terms/eula (and all terms incorporated into it by reference). The development and any use of the Plugin is at all times subject to the Jagex EULA.

### Permissions

#### HttpAccess
This plugin requests the HttpAccess permission for the Twitch API, the YouTube API, and RuneStream's own relay server at api.runestream.net. This permission is used to check whether followed channels are live and to load their chat. If the streamer features are turned on, it is also used to send the player's character name, worn equipment, inventory, money pouch, skills and quest progress to api.runestream.net, where they are shown to the streamer's viewers, and to receive Bit events and overhead text alerts from that server.

#### Combine permissions
HttpAccess is used on its own.

### Data Protection
This plugin uses the following information: the Twitch and YouTube channels the player follows; if the streamer features are on, the player's character name, worn equipment, inventory, money pouch, skills and quest progress; and the token the streamer pastes into the plugin settings.

This information is transmitted to api.runestream.net, which is hosted in the United States. The United States is not in the UK, EU or EEA and is not covered by a general UK adequacy regulation, so data sent there doesn't automatically receive the same legal protection it would within the UK, EU or EEA. The developer's privacy notice is available at https://runestream.net/privacy.

This endpoint secures the data with HTTPS only, and per-streamer OAuth tokens that are never exposed to viewers. The information can be accessed by the developer, on the server it runs on, and (via the Twitch extension) by the streamer's own viewers, since that's the whole point of the extension. All data rights requests should be submitted to this email address given above.

Game information is not stored by the plugin between sessions. Plugin settings are stored within the plugin between sessions.

---

## Tags (suggestions)
Streaming, Twitch, YouTube, Chat, Overlay, Utility

## Media
- Logo / listing image: modio-listing-1920x1080.png
- Gallery: gallery/gallery-01-chat.png to gallery-06-bit-events.png (1920×1080)
- Video: RuneStream-promo.mp4 (27 seconds, 1920×1080, no sound). mod.io takes videos as YouTube links, so upload it to YouTube first.
