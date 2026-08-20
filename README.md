# Omarchy Dashlane

A Dashlane widget for the [Omarchy](https://omarchy.org/) 4 Quickshell bar.

Search logins, copy passwords / usernames / OTP codes, and generate new
passwords from the top bar. It uses the official [Dashlane CLI](https://cli.dashlane.com/)
(`dcli`) so the vault stays zero-knowledge encrypted. Passwords are never
written to disk by this plugin.

## Install

```bash
omarchy plugin add https://github.com/calvin-archastro/omarchy-dashlane.git --enable
omarchy bar move cgrunewald.dashlane --section right
```

Then install and sign in to the CLI if you have not already:

```bash
# Linux x64 binary from https://github.com/Dashlane/dashlane-cli/releases
install -m 755 dcli-linux-x64 ~/.local/bin/dcli
dcli sync
```

`dcli` must be on your `PATH` or at `~/.local/bin/dcli`.

## Remove

```bash
omarchy plugin disable cgrunewald.dashlane
omarchy plugin remove cgrunewald.dashlane
```

That drops the bar widget and deletes the plugin checkout. Cached search
metadata (no passwords) lives in `~/.cache/omarchy/dashlane/` and can be
removed by hand if you want it gone too:

```bash
rm -rf ~/.cache/omarchy/dashlane
```

This plugin does not change Omarchy or Dashlane system config on install or
remove.

## Use

| Action | What it does |
|---|---|
| Left click | Open the picker |
| Right click | Open the Dashlane web app |
| Middle click | Refresh vault index |
| **Search** tab | Filter by title, username, email, or site |
| Click a login | Copy password |
| Username / OTP buttons | Copy those fields |
| **New** tab | Generate a password (`g`) |

The Dashlane CLI is read-only. **New** generates a password locally; **Copy
password & open Dashlane** copies it and opens the web app so you can save
the login there.

Copied secrets are sent to the clipboard over stdin (never argv) and cleared
after 30 seconds if the clipboard still holds them. The search index is
metadata only (title, URL, username, email) under `~/.cache/omarchy/dashlane/`
with `700`/`600` permissions.

## License

MIT
