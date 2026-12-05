# Full-duplex test firmware (one StackChan, Playkind gateway)

A build variant of this firmware that cancels the speaker's echo on the robot, so it keeps
listening while it speaks. A child can then interrupt Robo by voice, and the Playkind gateway
can run a full-duplex session for this robot. The normal build is unchanged; the variant is
meant for one test robot.

| | Stock build (`idf.py build`) | Full-duplex build (`./build_duplex.sh`) |
| --- | --- | --- |
| Echo cancellation | only for wake-word detection | also on the conversation audio (`CONFIG_USE_DEVICE_AEC`) |
| Listening | `auto`: microphone off while Robo speaks | `realtime`: microphone stays on |
| Hello to the server | `features.mcp` | `features.mcp`, `features.device_aec` |
| Speaker volume | 0–100 % | capped (`CONFIG_STACKCHAN_AEC_MAX_VOLUME`, 70 %) |
| Version | `1.6.2` | `1.6.2.<yymmdd>.<hhmm>` (UTC build time) |

Both builds understand `{"type":"tts","state":"stop","flush":true}`: a cut (barge-in, stop)
drops the audio still queued, so Robo stops at once.

The version stays dots and numbers only (no `-duplex` suffix): xiaozhi's OTA check refuses
any other version string, and the date part makes every duplex build newer than the stock
1.6.2 and than the build before it.

## Based on M5Stack firmware 1.6.2

This variant sits on top of M5Stack's StackChan firmware 1.6.2: ESP-IDF 6.1, xiaozhi-esp32
v2.5.2. What changed against the 1.6.0 variant (branch `claude/fervent-carson-s2w403`):

- **Echo reference: M5Stack's own.** 1.6.2 sets `AUDIO_INPUT_REFERENCE` and reads four 16-bit
  TDM slots from the ES7210 (slot 0 = MIC1, slot 1 = MIC3, the speaker loop) with the AW88298
  speaker on 32-bit slots, so both I2S directions share one 64 fs bit clock. That is what the
  1.6.0 variant's 4-slot fallback did; the variant's 2-slot layout, its 32-bit speaker
  conversion and the `duplex-4slot` CI artifact are gone. Kept: a slot override,
  `CONFIG_STACKCHAN_AEC_REF_TDM_SLOT` (default 1, `./build_duplex.sh --ref-slot N`), now only
  a change of the channel mask.
- **The codec moved.** 1.6.2 builds xiaozhi's `boards/m5stack/core-s3/cores3_audio_codec.cc`
  (patched by M5Stack) instead of a copy in `main/hal/board/`. The variant's volume cap,
  reference gain, slot override and level log are therefore hunks of
  `patches/xiaozhi-esp32.patch`, all behind `CONFIG_STACKCHAN_AEC_*` (off in the stock build).
- **New audio engine.** xiaozhi v2.5.2 replaced `afe_audio_processor.cc` with
  `audio/engines/afe_audio_engine.cc` and an AFE of type full duplex (`AFE_TYPE_FD`). The
  canceller modes are now *full duplex low cost* (default) and *full duplex high performance*;
  the old *VoIP* / *speech recognition* choices are gone. New: the echo-suppression level
  (`CONFIG_STACKCHAN_AEC_NLP_*`, default very aggressive as in xiaozhi).
- **Unchanged:** device AEC unlocked for `BOARD_TYPE_M5STACK_STACK_CHAN` in
  `main/Kconfig.projbuild` (xiaozhi's own list still lacks it), `features.device_aec` in the
  hello, the `flush` stop, WebRTC noise suppression and AGC options, the MCP tool
  `self.audio.get_levels`.
- **Fonts, wake word, assets.** 1.6.2 ships new fonts, emoji and the wake word model
  `wn9l_histackchan_tts3` in the *assets* partition. The first move from a 1.6.0 image must
  therefore be over USB (below), which writes app and assets together.

## What changed, and where

- `main/Kconfig.projbuild`: device AEC allowed for `BOARD_TYPE_M5STACK_STACK_CHAN`, and the
  menu *StackChan full duplex (test build)* with the settings below.
- `patches/xiaozhi-esp32.patch` (applied to xiaozhi-esp32 v2.5.2 by `fetch_repos.py`): M5Stack's
  1.6.2 patch plus the Playkind hunks: `cores3_audio_codec.{cc,h}` (volume cap, reference slot
  and gain, level log), `afe_audio_engine.cc` (canceller mode, suppression level, noise
  suppression, gain control), `websocket_protocol.cc` (`device_aec`), `application.cc` (`flush`).
- `main/hal/board/stackchan.cc`: the MCP tool `self.audio.get_levels` (level log builds only).
- `CMakeLists.txt`: variant overlay (`STACKCHAN_VARIANT`), generated overlay
  (`STACKCHAN_EXTRA_DEFAULTS`) and version override (`STACKCHAN_FW_VERSION`).
- `sdkconfig.defaults.duplex`: the variant's settings. `build_duplex.sh`: builds it into
  `build-duplex/` and collects `dist/duplex-<version>/`.
- `.github/workflows/firmware.yml`: builds both variants on every push to `firmware/`; the
  duplex image is the artifact `stackchan-duplex-firmware` of the run.

## Build

```bash
# ESP-IDF v6.1: https://docs.espressif.com/projects/esp-idf/en/v6.1/esp32s3/get-started/
. "$IDF_PATH/export.sh"
cd firmware
STACKCHAN_OTA_URL=https://gateway.playkind.studio/xiaozhi/<secret>/ota/ ./build_duplex.sh
```

`build_duplex.sh` runs `fetch_repos.py` when `xiaozhi-esp32/` is missing or carries another
patch (for example the 1.6.0 one): it then resets that checkout and moves it to v2.5.2.
`STACKCHAN_OTA_URL` is optional: the robot's own NVS entry (`wifi/ota_url`, written by
`stackchan-set-ota`) wins over it; the baked-in URL only helps after a factory reset.
Without ESP-IDF: take the `stackchan-duplex-firmware` artifact of the latest *StackChan
firmware* run in GitHub Actions (branch `claude/duplex-v1.6.2`).

## Install on the test robot

1. **Back up the whole flash first** (16 MB, cable in the base's USB-C port):

   ```bash
   python -m esptool --chip esp32s3 -p <PORT> read_flash 0 0x1000000 stackchan-flash-$(date +%F).bin
   ```

2. **Flash over USB** (writes bootloader, partition table, app and assets; not the NVS, so Wi-Fi,
   OTA address, servo calibration and binding stay). Required for the first 1.6.2-based image:

   ```bash
   cd dist/duplex-<version>        # or the unpacked CI artifact
   python -m esptool --chip esp32s3 -p <PORT> -b 460800 write_flash @flash_args
   ```

   Or `./build_duplex.sh --flash <PORT>` straight from the build.

3. **Check** on the serial monitor (`idf.py -B build-duplex monitor`): the line
   `Echo reference: 4-slot frame, slot 1, MIC1 gain 60 dB, MIC3 gain 30 dB, volume cap 70%`,
   then `AEC levels: …` once a second while the microphone is open. In the Studio
   (Admin → Creatures → Device → *Listening & firmware*) the robot shows "full duplex" after
   its first conversation, and the gateway transcript (Diagnostics) starts with
   `session started · … · full duplex`.

Later 1.6.2-based images can go over the air: Device → *Listening & firmware* → upload
`stack-chan.bin` (app only). The robot installs it on its next start (or Settings → update).
If it does not boot, the bootloader rolls back by itself; after three tries the gateway stops
offering it. Do not send a 1.6.2-based `stack-chan.bin` over the air to a robot still on a
1.6.0 image: its assets partition would not match.

## Measure, then tune (one change at a time)

The level log (`CONFIG_STACKCHAN_AEC_LEVEL_LOG=y`, on in the variant) prints once a second:

```
AEC levels: mic rms 812 peak 6120 | ref rms 2310 peak 15880 | speaker played 1000 ms
```

**Without a cable:** the same numbers are an MCP tool, `self.audio.get_levels`, which the
Playkind gateway reads on request: Studio → Device → *Listening & firmware* → *Echo levels* →
*Read*, or `GET /stackchan/<mac>/levels` with the admin token
(`{"status":"ok","mic_rms":812,"mic_peak":6120,"ref_rms":2310,"ref_peak":15880,"speaker_ms":1000,"age_ms":400}`).
The gateway never offers this tool to the conversation. `age_ms` above about 1500 means the
microphone is closed (no conversation open): start one first.

1. **Reference check.** Robo talks (Studio → Quick tests → *Say hello*), nobody in the room:
   `ref` must be clearly above zero while `speaker played` is high. Then a person talks, Robo
   silent: `ref` must stay near zero while `mic` rises. Otherwise: `./build_duplex.sh
   --ref-slot 2` (then 3).
2. **Reference level.** `ref peak` near 32767 while Robo is loud: clipped, lower
   `CONFIG_STACKCHAN_AEC_REF_GAIN_DB` (30 → 21 → 12). Below about 300: raise it.
3. **Microphone level.** 1.6.2 asks for 60 dB on MIC1 (the ES7210 datasheet maximum is 37.5 dB).
   `mic peak` near 32767 while Robo speaks means the microphone clips and no canceller can
   remove that echo: lower the volume cap first.
4. **Self-interruption test** (the main risk). Robo speaks 30 s at the capped volume, servos
   moving, camera on: the gateway transcript must show no `user` line and Robo must not stop.
   If it does: lower `CONFIG_STACKCHAN_AEC_MAX_VOLUME`, try
   `CONFIG_STACKCHAN_AEC_MODE_FD_HIGH_PERF`, check the robot's speaker is not touching the case.
5. **Barge-in.** A child talks over Robo: Robo must stop within half a second. If the child is
   not heard while Robo speaks, try `CONFIG_STACKCHAN_AEC_NLP_AGGR` (then `NORMAL`), and repeat
   test 4 after each step.
6. **Quiet voices.** A child speaks softly from 1.5 m: try `CONFIG_STACKCHAN_AEC_AGC=y`.
7. **Servo and room noise:** try `CONFIG_STACKCHAN_AEC_NS=y` (WebRTC noise suppression).
8. **CPU.** `CONFIG_FREERTOS_GENERATE_RUN_TIME_STATS` is on; with AEC, wake word, Opus, camera,
   display and servos together, watch for audio drop-outs (the high-performance canceller
   costs most).

Change a value in `sdkconfig.defaults.duplex` and run `./build_duplex.sh` again (it rebuilds the
sdkconfig when the defaults change), or use `idf.py -B build-duplex menuconfig` → *Xiaozhi
Assistant* → *StackChan full duplex (test build)*.

Once tests 1–5 hold for several minutes, set `GATEWAY_STACKCHAN_DUPLEX_MODEL` on the gateway to
the full-duplex model: only this robot switches, the stock robots keep their half-duplex session.

## Back to the stock firmware (rollback)

All of these go over USB, since they bring their own assets:

- **Stock 1.6.2:** `idf.py build flash` on M5Stack's 1.6.2 (`upstream/main`), or M5Stack's
  factory image. Keeps Wi-Fi and NVS.
- **The 1.6.0 duplex variant:** check out `claude/fervent-carson-s2w403`, set up ESP-IDF v5.5.4,
  `rm -rf xiaozhi-esp32 && python3 fetch_repos.py && ./build_duplex.sh --flash <PORT>` (its
  xiaozhi is v2.2.4, so the checkout must be fetched again).
- **Exactly as before:** the full-flash backup from step 1,
  `python -m esptool --chip esp32s3 -p <PORT> write_flash 0 stackchan-flash-<date>.bin`.

An over-the-air rollback to a 1.6.0 app is not safe: it would run against the 1.6.2 assets.
