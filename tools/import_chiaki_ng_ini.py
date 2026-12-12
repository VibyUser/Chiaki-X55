#!/usr/bin/env python3
"""Import one paired host from a Chiaki-ng QSettings INI file.

The output is a private chiaki-rocknix config and contains Remote Play keys.
This tool never prints secret values. Supply the console's current LAN IP;
Chiaki-ng stores the registered console MAC, not its current IP address.
"""

from __future__ import annotations

import argparse
import base64
import configparser
import ipaddress
import os
from pathlib import Path
import re
import sys
import tempfile


def parse_qbytearray(value: str, label: str) -> bytes:
    prefix = "@ByteArray("
    if not (value.startswith(prefix) and value.endswith(")")):
        raise ValueError(f"{label} is not a Qt @ByteArray value")

    text = value[len(prefix) : -1]
    result = bytearray()
    simple_escapes = {
        "0": 0,
        "a": 7,
        "b": 8,
        "t": 9,
        "n": 10,
        "v": 11,
        "f": 12,
        "r": 13,
        "\\": 92,
        '"': 34,
    }
    i = 0
    while i < len(text):
        if text[i] != "\\":
            result.extend(text[i].encode("utf-8"))
            i += 1
            continue
        i += 1
        if i >= len(text):
            raise ValueError(f"{label} ends with an incomplete escape")
        if text[i] == "x" and i + 2 < len(text) and re.fullmatch(r"[0-9A-Fa-f]{2}", text[i + 1 : i + 3]):
            result.append(int(text[i + 1 : i + 3], 16))
            i += 3
        elif text[i] in simple_escapes:
            result.append(simple_escapes[text[i]])
            i += 1
        else:
            # QSettings escapes punctuation by prefixing a backslash.
            result.extend(text[i].encode("utf-8"))
            i += 1
    return bytes(result)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ini", type=Path, help="Chiaki-ng profile INI")
    parser.add_argument("--index", default="1", help="Registered host index (default: 1)")
    parser.add_argument("--host-ip", required=True, help="Current LAN IP address of the PS4")
    parser.add_argument("--output", required=True, type=Path, help="Private output config path")
    parser.add_argument("--resolution", choices=("540p", "720p", "1080p"), default="720p")
    parser.add_argument("--fps", choices=(30, 60), type=int, default=30)
    parser.add_argument("--decoder", choices=("v4l2request", "software"), default="v4l2request")
    parser.add_argument("--force", action="store_true", help="Replace an existing output config")
    parser.add_argument("--dry-run", action="store_true", help="Validate input without writing keys")
    args = parser.parse_args()

    try:
        host_ip = str(ipaddress.ip_address(args.host_ip))
        ini = configparser.ConfigParser(interpolation=None, strict=True)
        ini.optionxform = str.lower
        if not ini.read(args.ini, encoding="utf-8"):
            raise ValueError("could not read the input INI")
        section = ini["registered_hosts"]
        prefix = args.index + "\\"

        def get(name: str) -> str:
            try:
                return section[prefix + name]
            except KeyError as exc:
                raise ValueError(f"registered host {args.index} is missing {name}") from exc

        target = int(get("target"))
        if target not in (0, 800, 900, 1000):
            raise ValueError("selected registered host is not identified as a PS4")
        rp_key = parse_qbytearray(get("rp_key"), "rp_key")
        regist_key = parse_qbytearray(get("rp_regist_key"), "rp_regist_key")
        server_mac = parse_qbytearray(get("server_mac"), "server_mac")
        if len(rp_key) != 16 or len(regist_key) != 16 or len(server_mac) != 6:
            raise ValueError("paired-host key lengths do not match Chiaki's expected format")
        nickname = get("server_nickname").replace("\n", " ").replace("\r", " ").strip()

        payload = (
            "# Private Chiaki X55 config; contains Remote Play authentication keys.\n"
            f"host_addr = {host_ip}\n"
            f"nickname = {nickname}\n"
            f"target = {target}\n"
            "psn_account_id = \n"
            f"rp_regist_key = {base64.b64encode(regist_key).decode('ascii')}\n"
            f"rp_key = {base64.b64encode(rp_key).decode('ascii')}\n"
            f"video_resolution = {args.resolution}\n"
            f"video_fps = {args.fps}\n"
            "codec = h264\n"
            f"decoder = {args.decoder}\n"
            "audio_boost = 1.00\n"
            "haptics = normal\n"
            "trigger_deadzone = 0.10\n"
            "bitrate = auto\n"
        )
        if args.dry_run:
            print("Valid Chiaki-ng pairing for PS4; both authentication keys decode correctly.")
            print(f"Console address supplied: {host_ip}; output path is ready.")
            return 0

        output = args.output.expanduser().resolve()
        output.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        os.chmod(output.parent, 0o700)
        if output.exists() and not args.force:
            raise ValueError("output already exists; pass --force to replace it")
        fd, tmp_name = tempfile.mkstemp(prefix=".chiaki-", dir=output.parent)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as stream:
                os.fchmod(stream.fileno(), 0o600)
                stream.write(payload)
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(tmp_name, output)
            os.chmod(output, 0o600)
        except Exception:
            try:
                os.unlink(tmp_name)
            except FileNotFoundError:
                pass
            raise
        print(f"Imported paired PS4 profile to {output} (permissions 0600).")
        print("Authentication values were not printed.")
        return 0
    except (OSError, ValueError, KeyError, configparser.Error) as exc:
        print(f"Import failed: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
