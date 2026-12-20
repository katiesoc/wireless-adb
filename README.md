# wireless-adb

**Interactive helper for pairing, connecting to and mirroring an Android phone over Wi-Fi with `adb` + `scrcpy`.**

One menu for the whole wireless ADB workflow — no memorizing ports or commands. It remembers your last IP and ports between runs.

![wireless-adb interactive menu](preview.png)

---

## Features

- **Pair** with Android 11+ Wireless debugging using the pairing port and 6-digit code
- **Connect** over Wi-Fi, or **connect and open the phone screen** with `scrcpy` in one step
- **Open the screen** again using the current connection
- Show connected devices, disconnect, or launch the USB fallback (`adb tcpip 5555`)
- Remembers the last IP, connect port and pairing port in `~/.config/adb-wireless/config`
- Prefers the `adb` bundled with the official `scrcpy` release when present, so both tools use the same adb version

---

## Requirements

- `adb` (Android platform-tools) — e.g. `sudo apt install adb`
- [`scrcpy`](https://github.com/Genymobile/scrcpy) — screen mirroring and PC control

If `scrcpy` is not in your distro's repositories (for example Debian 13), download the official Linux build from the [scrcpy releases page](https://github.com/Genymobile/scrcpy/releases), extract it, and symlink it:

```sh
mkdir -p ~/.local/opt/scrcpy
tar -xzf scrcpy-linux-x86_64-*.tar.gz -C ~/.local/opt/scrcpy --strip-components=1
mkdir -p ~/.local/bin
ln -s ~/.local/opt/scrcpy/scrcpy ~/.local/bin/scrcpy
```

---

## Phone setup (once)

1. **Settings → About phone → Software information** → tap **Build number** 7 times to enable Developer options.
2. **Settings → Developer options** → enable **USB debugging** and **Wireless debugging**.
3. Put the phone and computer on the **same Wi-Fi**.
4. Open **Wireless debugging** → **Pair device with pairing code**. The dialog shows an **IP address & port** (the pairing port) and a **6-digit WiFi pairing code**.

---

## Usage

```sh
chmod +x adb-wireless.sh
./adb-wireless.sh
```

Pair first:

1. Choose option **1) Pair phone**
2. Enter the phone's IP address, the **pairing port** from the dialog, and the **6-digit pairing code**
3. Go back to the main **Wireless debugging** screen — it shows a **different port** next to the IP

Then connect and mirror:

- Choose option **3) Connect and open phone screen** and enter the IP and the port shown on the main Wireless debugging screen.
- `scrcpy` opens the phone screen; you can control it with your mouse and keyboard.
- If the phone shows an **Allow USB debugging?** prompt, accept it.

Next time, the saved IP/ports are offered as defaults — press Enter to accept them. (The Wireless debugging port changes whenever Wireless debugging is turned off/on, so update it when needed.)

### Menu options

| Option | Action |
|---|---|
| 1 | Pair phone (pairing port + 6-digit code) |
| 2 | Connect over Wi-Fi |
| 3 | Connect and open phone screen (`scrcpy`) |
| 4 | Open phone screen with current connection |
| 5 | Show connected devices |
| 6 | Disconnect |
| 7 | USB fallback: `adb tcpip 5555` (needs a USB cable once) |
| 0 | Quit |

### Command shortcuts

```sh
./adb-wireless.sh                   # interactive menu
./adb-wireless.sh pair              # pair using Wireless debugging
./adb-wireless.sh connect           # connect over Wi-Fi
./adb-wireless.sh mirror            # open scrcpy for a connected device
./adb-wireless.sh connect-mirror    # connect, then open scrcpy
./adb-wireless.sh status            # list adb devices
./adb-wireless.sh disconnect        # disconnect TCP devices
./adb-wireless.sh legacy            # USB fallback: adb tcpip 5555
./adb-wireless.sh help
```

---

## Troubleshooting

- **Pairing fails**: check the IP, the pairing port (not the 6-digit code) and the code; both devices must be on the same Wi-Fi network.
- **Connect fails**: the port on the main Wireless debugging screen is different from the pairing port. Turning Wireless debugging off/on changes it — enter the current port.
- **Unauthorized device**: unlock the phone and accept the **Allow USB debugging?** prompt.
- **Older phone without the pairing dialog**: connect USB once with USB debugging enabled, choose option **7** (`adb tcpip 5555`), then unplug the cable and connect on port `5555`.
- **Stale connections**: option 6 disconnects TCP devices; run `adb kill-server` if adb gets stuck.

---

## License

[MIT](LICENSE)
