#!/usr/bin/env python3
"""Rex for Mac look-and-feel settings: export them to rex-settings.plist, or import them.

Only Workspace.* preferences and the update channel are tracked. Server, Tailscale, sync,
window positions and per-session state stay on the machine. Shortcuts recorded in the app,
such as the quick terminal's global hotkey, live in their own file: rex-shortcuts.json.
"""
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile

DOMAIN = "com.superlogical.rex"
HERE = os.path.dirname(os.path.abspath(__file__))
FILE = os.path.join(HERE, "rex-settings.plist")
SHORTCUTS_FILE = os.path.join(HERE, "rex-shortcuts.json")
SHORTCUTS = os.path.expanduser("~/Library/Application Support/com.superlogical.rex/Shortcuts/shortcuts.json")
EXTRA = {"RexAppUpdateChannel", "SUAutomaticallyUpdate", "SUEnableAutomaticChecks", "rex.developer-mode-enabled"}
STATE = {
    "Workspace.activityGroupingResetToPriority",
    "Workspace.lastFocusedSession",
    "Workspace.launchKeyboardLayoutID",
    "Workspace.programActivitySeen",
    "Workspace.sidebarCollapsed",
    "Workspace.sidebarShownHostIDs",
}


def tracked(key):
    return (key.startswith("Workspace.") or key in EXTRA) and key not in STATE


def read_domain():
    with tempfile.NamedTemporaryFile(suffix=".plist") as tmp:
        subprocess.run(["defaults", "export", DOMAIN, tmp.name], check=True)
        with open(tmp.name, "rb") as f:
            return plistlib.load(f)


def export():
    settings = {k: v for k, v in read_domain().items() if tracked(k)}
    with open(FILE, "wb") as f:
        plistlib.dump(settings, f, sort_keys=True)
    print("exported to %s:\n  %s" % (FILE, "\n  ".join(sorted(settings))))
    if os.path.exists(SHORTCUTS):
        shutil.copyfile(SHORTCUTS, SHORTCUTS_FILE)
        print("exported shortcuts to %s" % SHORTCUTS_FILE)


def rex_running():
    return subprocess.run(["pgrep", "-xq", "Rex"]).returncode == 0


def import_():
    if rex_running():
        sys.exit("quit Rex first: it writes its settings back on exit")
    with open(FILE, "rb") as f:
        settings = plistlib.load(f)
    try:
        domain = read_domain()
    except subprocess.CalledProcessError:
        domain = {}
    domain.update(settings)
    with tempfile.NamedTemporaryFile(suffix=".plist") as tmp:
        plistlib.dump(domain, tmp)
        tmp.flush()
        subprocess.run(["defaults", "import", DOMAIN, tmp.name], check=True)
    print("imported %d Rex settings" % len(settings))
    if os.path.exists(SHORTCUTS_FILE):
        os.makedirs(os.path.dirname(SHORTCUTS), exist_ok=True)
        shutil.copyfile(SHORTCUTS_FILE, SHORTCUTS)
        print("imported shortcuts to %s" % SHORTCUTS)


if __name__ == "__main__":
    commands = {"export": export, "import": import_}
    if len(sys.argv) != 2 or sys.argv[1] not in commands:
        sys.exit("usage: %s export|import" % sys.argv[0])
    commands[sys.argv[1]]()
