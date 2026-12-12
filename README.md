# Chiaki X55

**Chiaki X55** is a lightweight PlayStation Remote Play port for the Powkiddy X55 handheld running ROCKNIX. It packages the SDL2 frontend from [`chiaki-rocknix`](https://github.com/mercurious/chiaki-rocknix) as an EmulationStation Ports application and provides scripts to cross-compile it on an Apple Silicon Mac and install it over SSH.

The goal is to let the X55 connect directly to a PS4 on the local network, with no computer acting as a streaming host. The port uses the X55's built-in controls and display, starts in fullscreen, and keeps its console pairing configuration in ROCKNIX's private configuration directory.

## What is included

- An Apple Silicon to ROCKNIX AArch64 build script. It reads the target's shared libraries over SSH so the binary matches the installed ROCKNIX ABI.
- An installer that places the binary and Ports launcher on the X55 and adds an EmulationStation entry. It leaves any existing pairing configuration untouched.
- A Chiaki-ng INI importer that converts one already-registered PS4 profile to the flat config format used by `chiaki-rocknix`.
- An FFmpeg 9 compatibility patch, applied by the build script when needed.
- A controller-operated settings panel, opened with L3+R3, applied to the upstream source during build.
- A fullscreen SDL2 launcher that tries FFmpeg V4L2 Request hardware decoding first and falls back to software decoding if initialization fails.

The user interface and streaming protocol come from the upstream `chiaki-rocknix` project; this repository focuses on the X55 build, installation and pairing workflow.

## In-stream settings

Hold **L3+R3** until the settings panel opens. Use the D-pad to choose an item, left/right or **A** to change it, then choose **Apply and resume**. **B** or **Cancel** discards edits. The menu includes resolution, frame rate, bitrate, decoder, audio boost and trigger deadzone. Applying settings saves them to the private ROCKNIX config and reconnects the Remote Play session so negotiated video settings take effect.

## Hardware and validation

Target device: Powkiddy X55, Rockchip RK3566, Mali-G52, 1280 × 720 display, ROCKNIX.

Validated on one X55 running ROCKNIX 20261201 (Linux 7.3.5, glibc 2.44): a live 720p30 H.264 Remote Play session rendered on the device. FFmpeg opened the Hantro VPU using V4L2 Request and delivered NV12 frames to SDL. The `h264_v4l2m2m` decoder did not find a compatible device on that system image. The L3+R3 settings panel now cross-compiles, but its controls still need on-device validation. 720p60, audio output, all controller mappings, long-session stability and other ROCKNIX releases have not yet been fully validated.

## Build and install

On an Apple Silicon Mac, with the X55 reachable over SSH as `root`:

```sh
scripts/build_chiaki_x55.sh <X55-IP>
scripts/install_chiaki_x55.sh <X55-IP>
```

The build writes `out/chiaki` and downloads build tools and source archives into the ignored `work/` directory. By default it reads the target's installed shared libraries over SSH. If `work/sysroot/` already contains libraries captured from the same ROCKNIX image, `X55_USE_CACHED_SYSROOT=1` skips that SSH read. The installer does not install or replace system libraries. The X55's IP address is supplied by you at build and install time and is not stored in the repository.

## Pair an already registered PS4

This is the simplest option if the PS4 is already registered in Chiaki-ng on a computer. You need a copy of Chiaki-ng's QSettings INI file containing the `[registered_hosts]` section. Treat that file as a credential: it contains Remote Play authentication keys.

1. Make sure the PS4 is registered and working in Chiaki-ng. Copy its settings INI to your Mac; do not put it in this repository.
2. From the repository directory, convert the registered PS4 profile. Replace the placeholders with your own file path, PS4's current local IP and X55 IP:

   ```sh
   python3 tools/import_chiaki_ng_ini.py \
     <CHIAKI-NG-INI> \
     --host-ip <PS4-IP> \
     --output private/chiaki.conf
   ```

   If the file contains multiple registered consoles, select one with `--index <NUMBER>` (default: `1`). To validate the INI without writing the keys, add `--dry-run`.

3. Copy the generated private config to ROCKNIX and set restrictive permissions:

   ```sh
   scp private/chiaki.conf root@<X55-IP>:/storage/.config/chiaki/chiaki.conf
   ssh root@<X55-IP> 'chmod 600 /storage/.config/chiaki/chiaki.conf'
   ```

4. Launch **Chiaki X55** from EmulationStation's Ports section.

The importer defaults to 720p30 and V4L2 Request decoding. You can choose another setting with `--resolution 540p|720p|1080p`, `--fps 30|60` and `--decoder v4l2request|software`. `--force` replaces an existing local output file. The importer creates its output directory with mode `0700` and the config with mode `0600`; it never prints the authentication keys.

## Pair a PS4 from ROCKNIX

For a new registration, the upstream `chiaki` binary also has a command-line pairing flow. Wake the PS4, open **Settings → Remote Play → Link Device** and note the displayed eight-digit PIN. From a computer with SSH access to the X55, run the command below with the console's current LAN address, PIN and PSN Account ID in Base64 (16 decoded bytes):

```sh
ssh root@<X55-IP> \
  '/storage/roms/ports/chiaki-x55/chiaki regist --ps4 --host <PS4-IP> --pin <8-DIGIT-PIN> --account-id <ACCOUNT-ID-BASE64>'
```

The registration command writes the pairing keys to `/storage/.config/chiaki/chiaki.conf`. Keep that file private. This pairing mode requires the PSN Account ID value accepted by Chiaki; it does not mean that a PSN sign-in is needed for each local streaming session. If you already have a working Chiaki-ng registration, use the import method above instead of pairing again.

## Private data and security

Pairing files contain authentication keys that let a client connect to the registered console. Never commit, upload or share the Chiaki-ng INI, `private/chiaki.conf`, or a copy of the X55's `/storage/.config/chiaki/chiaki.conf`. This repository ignores `private/`, `*.ini`, `out/` and `work/`. The installer deliberately does not transfer or overwrite pairing data.

## License and attribution

This project follows the upstream AGPL-3.0-only license with OpenSSL exception. See `COPYING` and `LICENSES/AGPL-3.0-only-OpenSSL.txt`, and retain the upstream copyright notices. Chiaki X55 is an independent community project and is not endorsed or certified by Sony Interactive Entertainment.
