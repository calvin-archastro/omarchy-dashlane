#!/usr/bin/env python3
"""Talk to the official Dashlane CLI (dcli) without exposing secrets to QML."""

from __future__ import annotations

import json
import os
import secrets
import shutil
import string
import subprocess
import sys
import time

CACHE_PATH = os.path.expanduser("~/.cache/omarchy/dashlane/index.json")
CACHE_TTL_SEC = 5 * 60
PUBLIC_KEYS = ("id", "title", "url", "host", "login", "email", "hasOtp", "haystack")
SECRET_KEYS = {
    "password",
    "otpsecret",
    "otpurl",
    "otp",
    "note",
    "content",
    "pin",
    "secret",
    "secondarylogin",
}


def find_dcli() -> str | None:
    home = os.path.expanduser("~")
    candidates = [
        shutil.which("dcli"),
        os.path.join(home, ".local", "bin", "dcli"),
        "/usr/local/bin/dcli",
        "/usr/bin/dcli",
    ]
    for path in candidates:
        if path and os.path.isfile(path) and os.access(path, os.X_OK):
            return path
    return None


def run_dcli(dcli: str, args: list[str], timeout: int) -> tuple[int, str, str]:
    env = os.environ.copy()
    env.setdefault("TERM", "dumb")
    try:
        completed = subprocess.run(
            [dcli, *args],
            check=False,
            capture_output=True,
            text=True,
            timeout=timeout,
            stdin=subprocess.DEVNULL,
            env=env,
        )
    except FileNotFoundError:
        return 127, "", "dcli not found"
    except subprocess.TimeoutExpired:
        return 124, "", "Dashlane CLI timed out (vault may be locked)"
    return completed.returncode, completed.stdout.strip(), completed.stderr.strip()


def emit(payload: dict) -> None:
    json.dump(payload, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")


def parse_status_text(text: str) -> dict:
    logged_in = False
    locked = True
    login = ""
    for line in text.splitlines():
        lower = line.lower()
        if lower.startswith("logged in:"):
            logged_in = "yes" in lower
        elif lower.startswith("login:"):
            login = line.split(":", 1)[1].strip()
        elif lower.startswith("locked:"):
            locked = "yes" in lower
    if not logged_in:
        locked = True
    if logged_in and not locked:
        status_text = "Unlocked"
    elif logged_in:
        status_text = "Locked"
    else:
        status_text = "Not signed in"
    return {
        "loggedIn": logged_in,
        "locked": locked,
        "login": login,
        "statusText": status_text,
    }


def cmd_status() -> dict:
    dcli = find_dcli()
    if not dcli:
        return {
            "ok": True,
            "installed": False,
            "loggedIn": False,
            "locked": True,
            "login": "",
            "statusText": "CLI not installed",
        }
    code, stdout, stderr = run_dcli(dcli, ["status"], timeout=8)
    parsed = parse_status_text(stdout)
    if code != 0 and not parsed["loggedIn"]:
        return {
            "ok": True,
            "installed": True,
            "loggedIn": False,
            "locked": True,
            "login": "",
            "statusText": stderr.splitlines()[-1] if stderr else "Not signed in",
        }
    parsed.update({"ok": True, "installed": True})
    return parsed


def host_label(url: str) -> str:
    value = url.strip()
    for prefix in ("https://", "http://"):
        if value.lower().startswith(prefix):
            value = value[len(prefix) :]
            break
    return value.split("/", 1)[0]


def public_item(raw: dict) -> dict:
    ident = str(raw.get("id") or "").strip()
    title = str(raw.get("title") or "").strip()
    url = str(raw.get("url") or "").strip()
    login = str(raw.get("login") or "").strip()
    email = str(raw.get("email") or "").strip()
    secondary = str(raw.get("secondaryLogin") or "").strip()
    username = login or email or secondary
    host = host_label(url)
    haystack = " ".join(
        part.lower() for part in (title, url, host, login, email, secondary, username) if part
    )
    return sanitize_item({
        "id": ident,
        "title": title or host or username or "Untitled",
        "url": url,
        "host": host,
        "login": username,
        "email": email,
        "hasOtp": bool(raw.get("otpSecret") or raw.get("otpUrl")),
        "haystack": haystack,
    })


def sanitize_item(item: dict) -> dict:
    clean = {}
    for key in PUBLIC_KEYS:
        if key not in item:
            continue
        value = item[key]
        if key == "hasOtp":
            clean[key] = bool(value)
        else:
            clean[key] = str(value or "")
    return clean


def drop_secrets(raw: dict) -> None:
    for key in list(raw.keys()):
        if str(key).lower() in SECRET_KEYS or "pass" in str(key).lower():
            raw[key] = None
            del raw[key]


def read_cache() -> dict | None:
    try:
        with open(CACHE_PATH, encoding="utf-8") as handle:
            payload = json.load(handle)
    except (OSError, json.JSONDecodeError):
        return None
    if not isinstance(payload, dict) or not isinstance(payload.get("items"), list):
        return None
    payload["items"] = [sanitize_item(row) for row in payload["items"] if isinstance(row, dict)]
    fetched = float(payload.get("fetchedAt") or 0)
    payload["fresh"] = (time.time() - fetched) < CACHE_TTL_SEC
    return payload


def write_cache(items: list[dict]) -> None:
    directory = os.path.dirname(CACHE_PATH)
    os.makedirs(directory, exist_ok=True)
    os.chmod(directory, 0o700)
    public_items = [sanitize_item(item) for item in items]
    fd = os.open(CACHE_PATH, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        json.dump({"fetchedAt": time.time(), "items": public_items}, handle)
    os.chmod(CACHE_PATH, 0o600)


def fetch_items() -> tuple[list[dict], str]:
    dcli = find_dcli()
    code, stdout, stderr = run_dcli(dcli, ["password", "-o", "json"], timeout=45)
    if code != 0:
        return [], stderr.splitlines()[-1] if stderr else "Could not read vault"
    try:
        payload = json.loads(stdout) if stdout else []
    except json.JSONDecodeError:
        return [], "Unexpected CLI output"
    stdout = ""
    if isinstance(payload, dict):
        payload = [payload]
    items = []
    for row in payload:
        if not isinstance(row, dict):
            continue
        item = public_item(row)
        drop_secrets(row)
        items.append(item)
    payload = None
    write_cache(items)
    return items, ""


def cmd_list(refresh: bool = False) -> dict:
    status = cmd_status()
    if not status.get("installed") or not status.get("loggedIn") or status.get("locked"):
        error = ""
        if not status.get("installed"):
            error = ""
        elif not status.get("loggedIn"):
            error = "Sign in with dcli sync"
        else:
            error = "Unlock the vault with dcli sync"
        return {"ok": True, "items": [], "status": status, "error": error, "cached": False}

    cached = None if refresh else read_cache()
    if cached and cached.get("fresh"):
        return {
            "ok": True,
            "items": cached["items"],
            "status": status,
            "error": "",
            "cached": True,
        }

    items, error = fetch_items()
    if error and cached:
        return {
            "ok": True,
            "items": cached["items"],
            "status": status,
            "error": error,
            "cached": True,
        }
    return {
        "ok": not error,
        "items": items,
        "status": status,
        "error": error,
        "cached": False,
    }


def copy_clipboard(text: str) -> bool:
    for command in (["wl-copy"], ["xclip", "-selection", "clipboard"]):
        if not shutil.which(command[0]):
            continue
        try:
            completed = subprocess.run(
                command,
                input=text,
                text=True,
                timeout=3,
                check=False,
            )
        except (OSError, subprocess.TimeoutExpired):
            continue
        if completed.returncode == 0:
            return True
    return False


def cmd_generate(length: int, symbols: bool) -> dict:
    length = max(8, min(64, int(length)))
    pools = [string.ascii_lowercase, string.ascii_uppercase, string.digits]
    if symbols:
        pools.append("!@#$%^&*()-_=+[]{};:,.?")
    alphabet = "".join(pools)
    chars = [secrets.choice(pool) for pool in pools]
    chars.extend(secrets.choice(alphabet) for _ in range(length - len(chars)))
    secrets.SystemRandom().shuffle(chars)
    password = "".join(chars)
    return {
        "ok": True,
        "password": password,
        "length": length,
        "symbols": symbols,
        "copied": False,
        "message": "Generated password",
    }


def read_stdin() -> str:
    return sys.stdin.read()


def clipboard_contents() -> str:
    for command in (["wl-paste", "--no-newline"], ["xclip", "-selection", "clipboard", "-o"]):
        if not shutil.which(command[0]):
            continue
        try:
            completed = subprocess.run(command, check=False, capture_output=True, text=True, timeout=3)
        except (OSError, subprocess.TimeoutExpired):
            continue
        if completed.returncode == 0:
            return completed.stdout
    return ""


def clear_clipboard() -> None:
    if shutil.which("wl-copy"):
        subprocess.run(["wl-copy", "--clear"], check=False, timeout=3)
        return
    copy_clipboard("")


def cmd_copy_text(text: str) -> dict:
    if not text:
        return {"ok": False, "message": "Nothing to copy"}
    copied = copy_clipboard(text)
    return {
        "ok": copied,
        "message": "Copied" if copied else "Could not copy to clipboard",
    }


def cmd_clear_clipboard_if(expected: str) -> dict:
    if expected and clipboard_contents() == expected:
        clear_clipboard()
        return {"ok": True, "message": "Clipboard cleared"}
    return {"ok": True, "message": "Clipboard left unchanged"}


def cmd_copy(ident: str, field: str) -> dict:
    allowed = {"password", "login", "email", "otp"}
    if field not in allowed:
        field = "password"
    dcli = find_dcli()
    args = ["password", f"id={ident}", "-f", field]
    code, stdout, stderr = run_dcli(dcli, args, timeout=15)
    text = stdout or stderr
    if code != 0:
        return {
            "ok": False,
            "message": text.splitlines()[-1] if text else f"Could not copy {field}",
        }
    message = text.splitlines()[-1] if text else f"Copied {field}"
    return {"ok": True, "message": message}


def main() -> int:
    action = sys.argv[1] if len(sys.argv) > 1 else "status"
    if action == "status":
        emit(cmd_status())
        return 0
    if action in ("list", "search"):
        refresh = "--refresh" in sys.argv[2:]
        emit(cmd_list(refresh=refresh))
        return 0
    if action == "generate":
        length = 20
        symbols = True
        if len(sys.argv) > 2 and sys.argv[2].isdigit():
            length = int(sys.argv[2])
        if len(sys.argv) > 3:
            symbols = sys.argv[3] not in ("0", "false", "no")
        emit(cmd_generate(length, symbols))
        return 0
    if action == "copy-text":
        emit(cmd_copy_text(read_stdin()))
        return 0
    if action == "clear-clipboard-if":
        emit(cmd_clear_clipboard_if(read_stdin()))
        return 0
    if action == "copy":
        ident = sys.argv[2] if len(sys.argv) > 2 else ""
        field = sys.argv[3] if len(sys.argv) > 3 else "password"
        if ident.startswith("--"):
            ident = ""
        if not ident:
            emit({"ok": False, "message": "Missing item id"})
            return 1
        emit(cmd_copy(ident, field))
        return 0
    emit({"ok": False, "error": f"Unknown action: {action}"})
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
