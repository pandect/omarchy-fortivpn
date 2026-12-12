# FortiVPN bar widget for Omarchy

An [Omarchy](https://omarchy.org) bar widget that connects
[openfortivpn](https://github.com/adrienverge/openfortivpn) with **SAML / SSO
login**, opens the login page in your browser automatically, and shows the
tunnel state, all as a **normal user, without `sudo`**.

| Icon                              | Meaning                                         |
|-----------------------------------|-------------------------------------------------|
| green shield with a check mark    | connected (tooltip shows the VPN address)       |
| grey crossed-out shield, dimmed   | disconnected                                    |
| VPN icon, pulsing                 | waiting for SAML login / connecting             |
| red crossed-out shield            | failed (see `journalctl -u openfortivpn-saml`)  |

- **Left click:** connect (opens the SAML login page) or disconnect.
- **Right click** while connecting: open the login page again.
- **Keybinding:** `omarchy-shell fortivpn.bar toggle` (also `connect` and `disconnect`)

## Requirements

- Omarchy with the Quickshell-based bar (`omarchy-shell`)
- `openfortivpn` (`omarchy pkg add openfortivpn`)
- A working `/etc/openfortivpn/config` for your gateway, for example:

  ```ini
  host = vpn.example.com
  port = 443
  # trusted-cert = <sha256 the first connection prints, if needed>
  ```

  If `sudo openfortivpn --saml-login -v` already works for you, this file is fine.

## Install

```bash
git clone https://github.com/pandect/omarchy-fortivpn ~/.config/omarchy/plugins/fortivpn.bar
omarchy bar put fortivpn.bar --section right
```

Then do the one-time setup below so it can run without root.

## Running openfortivpn without root

openfortivpn has to create a `ppp` network interface and change routes and
DNS, which only root can do. So `openfortivpn` itself still runs as root, but
**you** never need to: it runs as a systemd **system service**, and a
**polkit rule** lets your user start and stop *that one service* without a
password. You never get a root shell, and nothing else is unlocked.

### Option A: the setup script

In a terminal (it asks for your password once):

```bash
sudo ~/.config/omarchy/plugins/fortivpn.bar/scripts/install-system
```

It installs the two files described in option B and changes nothing else.

### Option B: by hand

**1. The service.** Create `/etc/systemd/system/openfortivpn-saml.service`:

```ini
[Unit]
Description=OpenFortiVPN (SAML login)
After=network-online.target
Wants=network-online.target

[Service]
# openfortivpn reports READY to systemd once the tunnel is up, so
# "activating" = waiting for login, "active" = connected.
Type=notify
# Uses /etc/openfortivpn/config, same as running it by hand.
ExecStart=/usr/bin/openfortivpn --saml-login -v
# Leave time to log in in the browser.
TimeoutStartSec=5min
# Don't reconnect on its own; that would open a new login page.
Restart=no
PrivateTmp=true
```

**2. The permission.** Create `/etc/polkit-1/rules.d/50-openfortivpn-saml.rules`,
replacing `YOUR_USER` with your login name (`whoami`):

```js
polkit.addRule(function (action, subject) {
  if (action.id == "org.freedesktop.systemd1.manage-units" &&
      action.lookup("unit") == "openfortivpn-saml.service" &&
      subject.user == "YOUR_USER") {
    var verb = action.lookup("verb");
    if (verb == "start" || verb == "stop" || verb == "restart")
      return polkit.Result.YES;
  }
});
```

**3. Reload systemd:**

```bash
sudo systemctl daemon-reload
```

polkit picks up the rule file on its own.

### Use it without sudo

From the widget, or from any terminal:

```bash
systemctl start openfortivpn-saml     # connect
systemctl stop openfortivpn-saml      # disconnect
systemctl status openfortivpn-saml    # state
journalctl -u openfortivpn-saml -f    # live log, including the SAML login URL
```

If `systemctl start` asks for a password, the polkit rule is not matching:
check the user name in it.

### How the browser opens by itself

With `--saml-login`, openfortivpn starts a small local web server and logs
`Authenticate at '<url>'`. The widget reads that line from **this run's**
journal entries and opens the URL with your default browser
(`omarchy-launch-browser`, falling back to `xdg-open`). After you log in, the
gateway redirects back to openfortivpn's local server and the tunnel comes up.

Reading the system journal needs membership of `wheel`, `adm` or
`systemd-journal`. Omarchy users are in `wheel` by default.

## Files

```
BarWidget.qml                     the bar widget
scripts/fortivpn-ctl              status / connect / disconnect / login helper
scripts/install-system            one-time root setup (option A)
system/openfortivpn-saml.service  the systemd unit
system/50-openfortivpn-saml.rules the polkit rule (template)
```

## Uninstall

```bash
sudo rm /etc/systemd/system/openfortivpn-saml.service \
        /etc/polkit-1/rules.d/50-openfortivpn-saml.rules
sudo systemctl daemon-reload
rm -rf ~/.config/omarchy/plugins/fortivpn.bar
```

Then delete the `{"id": "fortivpn.bar"}` entry from `bar.layout` in
`~/.config/omarchy/shell.json`.

## Troubleshooting

- **Widget doesn't update after editing its files:** `omarchy restart shell`.
- **No login page opens:** `journalctl -u openfortivpn-saml -n 30` and look
  for the `Authenticate at` line or an error from openfortivpn.
- **"Not set up yet" notification:** the service isn't installed; run the
  setup above.

## License

MIT
