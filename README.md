# SyncSpeaker

Play the same song on several iPhones at once, in sync, so they act like one big speaker.

## How it works

- Phones find each other with Apple's peer-to-peer networking (Bluetooth + Wi-Fi, no internet needed). Up to 8 phones.
- The **host** picks a song from the Files app (MP3, M4A, WAV, AIFF). It's sent to every guest.
- Each guest measures the clock difference to the host (NTP-style pings), and every phone starts the song at the same moment, compensating for its own speaker latency.
- Late joiners catch up automatically.

Apple Music and Spotify tracks are DRM-protected, so no app can rebroadcast them — use your own audio files.

## Using it

1. Host: open the app → **Host a party** → **Choose a song**.
2. Everyone else: **Join a party** → tap the host's name. Allow *Local Network* when asked.
3. When every phone shows a green check, press play.
4. If one phone sounds slightly off, use **Fine-tune timing** on that phone, or **Re-sync all phones** on the host.

Keep the app open on screen during the party (it keeps the screen awake).

## Getting the IPA

Every push to the `syncspeaker` branch runs **Actions → Build IPA** and publishes an unsigned `SyncSpeaker.ipa` under **Releases**. Sideload it with your usual tool.

## Building locally (Mac)

```sh
brew install xcodegen
xcodegen generate
open SyncSpeaker.xcodeproj
```
