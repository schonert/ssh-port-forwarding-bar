<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/cover-night.jpg">
  <img src="assets/cover.jpg" alt="SSH Port Forwarding Bar with a green dot and “2 active” beside devbox and the host power button on the right" width="100%">
</picture>

# SSH Port Forwarding Bar

Forward ports over SSH from the macOS menu bar. Your tunnels stay open when you close Terminal or switch editors.

- Use the SSH client built into macOS with your existing aliases, keys, agent, and jump hosts.
- Label ports and switch them on or off individually or for a whole host.
- Launch at login and reconnect after sleep or a network interruption.

## Install

SSH Port Forwarding Bar is in early development and requires **macOS 14 or later** on Apple silicon or Intel. If no release is available yet, [build from source](#build-from-source).

1. Download `ssh-port-forwarding-bar-macos-universal.dmg` and `SHA256SUMS.txt` from the same [GitHub release](https://github.com/schonert/ssh-port-forwarding-bar/releases).
2. In Terminal, verify the disk image. These commands assume both files are in your Downloads folder.

   ```sh
   cd ~/Downloads
   shasum -a 256 -c SHA256SUMS.txt
   ```

3. Continue only if you see `ssh-port-forwarding-bar-macos-universal.dmg: OK`. Open the disk image and drag **SSH Port Forwarding Bar** into **Applications**.
4. Open the app from **Applications**. Look for the double chevron **»** in the menu bar.

### Updates

If you’re running 0.1.14 or earlier, install the latest DMG once to get the updater. Starting with 0.1.15, the app asks on first launch whether it can check for updates daily and download them automatically.

Choose **Check for Updates…** in the menu bar to check now. When an update is available, the button shows the new version. Use the **…** button beside it to change automatic checks and **Download and install on quit**.

Installing immediately restarts the app and interrupts active tunnels. If you enable automatic downloads, the app can install a verified update when you quit. Enabled ports reconnect the next time you open the app.

### macOS first launch

The app is signed ad hoc and hasn’t been notarized by Apple.

> **Only proceed if you trust the source and the checksum matched.** If macOS says the app is damaged or will harm your Mac, stop and [check Apple’s guidance](https://support.apple.com/en-us/102445).

Use these steps only if Gatekeeper says it can’t verify the developer or check the app for malicious software.

1. Dismiss the warning with **Done**.
2. Open **System Settings → Privacy & Security** and scroll down to **Security**.
3. Click **Open Anyway** next to **SSH Port Forwarding Bar** and confirm. If the button has disappeared, try opening the app again.

## Set up an SSH host

The app finds host aliases in `~/.ssh/config` and the files it includes. If you already have an alias that works without prompts, [forward a port](#forward-a-port).

To create an alias, add an entry like this to `~/.ssh/config`. Replace the example address and username with your own.

```sshconfig
Host homelab
    HostName home.example.com
    User your-username
```

In Terminal, run `ssh homelab` to check that you can sign in. Type `exit` to disconnect. The app runs SSH in the background, so sign-in needs to work without a password or confirmation prompt.

## Forward a port

Suppose a website is running on port `3000` on `homelab`. Port forwarding lets you open it on your Mac by sending traffic through SSH to the remote computer.

1. Click **»** in the menu bar and choose **See all hosts**.
2. Expand **homelab** and click **Add port**.
3. Enter `3000` in **Local**. Leave **Remote** blank to use the same port on both computers. Add an optional label and press Return.
4. Once the port is active, open `http://127.0.0.1:3000` in your Mac’s browser.

<p align="center">
  <img src="assets/all-hosts.png" alt="Configured and other SSH hosts in dark mode with Add port available under homelab" width="350" valign="top">
  <img src="assets/add-port.png" alt="Adding a port to homelab in light mode with Local, Remote, and Label fields" width="350" valign="top">
</p>

**Already using port 3000 on your Mac?** Enter a free port in **Local** and type `3000` in **Remote**. The `3010 → 3000` example on `devbox` lets you open the site at `http://127.0.0.1:3010` on your Mac.

## Manage ports

Every host with a saved forward appears in the [main menu](assets/active-hosts.png) and expands by default. Switching off the last port keeps the host in place. Click a host name to collapse or expand it.

A forward appears gray until SSH confirms it’s listening on your Mac. A host appears gray when none of its forwards are listening. You can still edit or switch on gray ports.

Choose **See all hosts** to find SSH aliases without saved forwards. Starting a forward moves its host to the top of **Configured**. Choose **Configured only** or reopen the menu to return to your saved forwards.

| Task | Menu control |
| --- | --- |
| Start or stop a tunnel | Use the switch beside the port. The power button controls all ports on that host. |
| Edit or remove a port | Click the port to edit it. Hover over the row to read a long label or reveal the trash icon. |
| Restore enabled ports at sign-in | Turn on **Launch at login**. |
| Close all the app’s tunnels | Choose **Quit** or press **⌘Q**. Your other SSH sessions stay open. |

## Settings and privacy

The app leaves `~/.ssh/config` unchanged. It saves your forwards in `~/.ssh/port_forwarding`, a plain-text file you can edit directly. The app has no accounts or telemetry. Update checks contact GitHub Releases and send no SSH configuration, port details, or credentials.

```sshconfig
Host homelab
    LocalForward 3000 127.0.0.1:3000 # Website
    # LocalForward 8080 127.0.0.1:8080 # API
```

The first port is on your Mac. The port after `127.0.0.1:` is on the remote computer. A leading `#` keeps the forward saved but switched off. A trailing comment supplies the label.

Keep `~/.ssh/port_forwarding` out of SSH `Include` directives so other sessions won’t try to open the same ports. Reopen the menu to load manual edits.

## Troubleshooting

| What you see | What to check |
| --- | --- |
| A host is missing | Look under **See all hosts**. Use a named alias such as `Host homelab` in your SSH config. Wildcards like `Host *` won’t appear. |
| **Connection issue** | Expand the host to read the error under the port. Test your alias with `ssh -o BatchMode=yes homelab` in Terminal. Once SSH works without prompts, click **Retry**. |
| The port is active but the page won’t load | SSH opened the port on your Mac. Check that the website is running on the remote computer and that **Remote** matches its port. |

## Build from source

The app uses Swift and SwiftUI. Swift Package Manager fetches [Sparkle](https://sparkle-project.org/) for updates. With Xcode installed, clone the repository and run the app from Terminal.

```sh
git clone https://github.com/schonert/ssh-port-forwarding-bar.git
cd ssh-port-forwarding-bar
swift run
```

Look for **»** in the menu bar. Quit the running app before building and opening the standalone bundle from the repository root.

```sh
swift test
./make-app.sh
open ".build/SSH Port Forwarding Bar.app"
```

Automatic updates are disabled for `swift run`, `./make-app.sh`, and `./update-local`. To update a local installation, quit the app and run `./update-local`. This builds your working copy, including uncommitted changes, and replaces the app in `/Applications`. For a per-user installation, run `./update-local --applications-dir ~/Applications`.

To create the universal disk image and checksum, run `./packaging/package.sh` with Python 3.10 or later installed. The script installs `dmgbuild` in a virtual environment under `.build/` and writes the release files to `.build/packages/`.

## Contributing and releases

[Bug reports](https://github.com/schonert/ssh-port-forwarding-bar/issues), documentation fixes, and pull requests are welcome. Include your macOS version, what you tried, and what happened. Replace private hostnames, addresses, and usernames with examples in logs and screenshots. Never share credentials or private keys.

Run `swift test` before pushing. Bump [VERSION](VERSION) for app or packaging changes.

### Menu QA

`swift test` checks the menu in a reused macOS window with synthetic hosts. It opens the host list, hides and reopens the window, then compares the window position, size and rendered image with the first open. It also checks that keyboard focus clears on close. A separate test starts a forward at the bottom of a long list using a fake SSH executable and checks the order and scroll position.

For visual review, download the **menu-screenshots** artifact from the build or run `SSH_PORT_FORWARDING_BAR_SCREENSHOTS=.build/menu-screenshots swift test`. Compare **first-open-9** with **reopened-9**, check the disclosure arrows and footer in **hosts-9** and **hosts-30**, and verify that **promoted** shows the new listener above the other hosts.

### Releases

The [build workflow](.github/workflows/build.yml) tests and packages pull requests and pushes to `main`. Once a push to `main` passes, the release job signs the DMG and Sparkle feed, verifies both signatures, and publishes the disk image, `appcast.xml`, checksum, and license once per version. The app reads the feed from the latest GitHub release. The feed points to the exact version’s DMG.

The app embeds [the public update key](packaging/sparkle.pub). The matching private key is stored in the maintainer’s Keychain as **SSH Port Forwarding Bar — Sparkle signing key** under the account `com.github.schonert.ssh-port-forwarding-bar`. GitHub Actions uses the `SPARKLE_PRIVATE_KEY` secret in the `sparkle` environment, restricted to `main`. Pull requests need no signing secret. Keep a secure backup of the signing key. Replacing it without [planning key rotation](https://sparkle-project.org/documentation/#rotating-signing-keys) can prevent existing installations from updating.

## License and disclaimer

SSH Port Forwarding Bar is provided **as is**, without warranty. You use it at your own risk. See the [MIT License](LICENSE) for the full terms and limits on liability.

Only forward services you’re authorized to access. The app listens on `127.0.0.1` on your Mac. Other apps on the same Mac can connect to those ports while the tunnels are open.
