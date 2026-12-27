# App UI

[Deutsch](app-ui.de.md)

![Snapclient with the App UI on three phones](img/app-ui-hero.jpg)

A single page web UI for phones and desktops, in English and German, light and dark. It replaces the
settings pages when `CONFIG_SNAPCLIENT_APP_UI` is set (HTTP Server Setting in menuconfig). The
option is on for the Amped-ESP32-S3-Plus and off for all other boards. Boards with a
TAS5805M get an additional view for the [amplifier](#amplifier-louder-audio-brick). Both UIs use the same
requests to the board.

The screens in the pictures show the real page with sample data.

## Quick start

1. Flash the firmware and connect the board to your Wi-Fi.
2. Open the board's IP address on a phone or PC and set the [device password](#device-password). That is
   possible only in the first 10 minutes after power-on.
3. **Network:** give the board a name and, if it isn't found by itself, enter the Snapserver.
   After a restart the page is also at `http://<name>.local/`.
4. **Home:** play music for an hour and look at the dropouts.

## Home: signal, dropouts and buffer

![Home on a PC and a phone](img/app-ui-dropouts.jpg)

The chart shows the Wi-Fi signal of the last hour, one value per minute, with a dot where playback
dropped out. It is kept in RAM and starts empty after a restart.

- **Dropouts since start** counts interruptions of playback. A pause of the stream looks almost the
  same to the player, so an interruption counts only if it was shorter than 1 s, if audio arrived
  too late in the meantime, or if the connection to the server was lost. Restarts within 2 s are one
  dropout.
- **Traffic lights** rate two values:

  |              | good         | fair           | weak / low    |
  |--------------|--------------|----------------|---------------|
  | Wi-Fi signal | from -67 dBm | -68 to -75 dBm | below -75 dBm |
  | Buffer       | from 70 %    | 30 to 70 %     | below 30 %    |

  The buffer is rated against the buffer set on the server (`buffer` in `snapserver.conf`).

## Sound

![The Sound view with the frequency response](img/app-ui-sound.jpg)

The DSP modes neutral, bass and treble, bass boost and bi-amp (see [configuration.md](configuration.md)).
Changes are audible right away. The curve is simplified, it is not a measurement.

## Amplifier (Louder, Audio Brick)

The view Amp is there on boards with a TAS5805M or TAS5825M. Adjust it while music plays: without a
stream the chip has no clock and may not take over a value. The view has
been tried with sample data only, not with a real amplifier.

- **Status:** state of the chip and its faults, for example over temperature. The missing clock between
  two songs is not shown as a fault.
- **Output:** analog gain from 0 to -15.5 dB, and the channels (stereo, swapped, mono, left or right only).
- **Channel level:** -24 to +24 dB for each channel.
- **Equalizer:** 15 bands from 20 Hz to 16 kHz with +/-15 dB, the same for both channels or left and right
  separately. *Crossover* gives each channel a low-pass or high-pass from 60 to 150 Hz instead.
- **Expert:** speaker connection (BTL or PBTL), modulation, switching frequency and class D bandwidth.
  BTL or PBTL has to match the wiring of the speakers, otherwise the amplifier can be damaged.

The Sound view works in the ESP32, before the amplifier. If both change the bass, the effects add up.

## Device password

Viewing works without a login, every change needs the device password of
[web_auth](../components/web_auth/README.md). The page asks for it with the first change and keeps the
login until the browser tab is closed or the board restarts. System changes the password and resets the
board to its factory settings. Old data stays readable in the flash after that: erase it over USB before
you give the board away.

## Power saving

The switch under Network is on by default, as on all boards: while nothing plays, the board uses the Wi-Fi
power save mode from menuconfig and light sleep. Switched off, the radio and the CPU always stay awake.

## Scripts

`GET /api/live` returns the values of the Home view as JSON, without a login. For changes and firmware
updates use `tools/web_auth.py`, see [web_auth](../components/web_auth/README.md).

## Size

App UI on against off, otherwise the same options, IDF 5.5.5:

|                      | firmware image | static internal RAM | IRAM |
|----------------------|----------------|---------------------|------|
| Amped-ESP32-S3-Plus  | -28832 B       | +280 B              | 0    |
| Louder-ESP32-S3-Plus | -22976 B       | +200 B              | 0    |
| Louder-ESP32         | -22896 B       | +200 B              | 0    |
| ADAU1961, no PSRAM   | -22784 B       | +288 B              | 0    |
