#!/bin/sh

# If $SHELL is /bin/sh or unset, then set bash if possible
[ "${SHELL:-/bin/sh}" != /bin/sh ] || {
  for b in /usr/local/bin/bash /usr/bin/bash /bin/bash /bin/sh; do
    [ -x "$b" ] && { export SHELL="$b"; break; }
  done
}

. /System/Library/Makefiles/GNUstep.sh

# A session started on another display (remote desktop through xrdp, a nested
# X server) must keep its display; :0 is only the default of the local login.
export DISPLAY="${DISPLAY:-:0}"

export PATH=$HOME/Library/Tools:/Local/Library/Tools:/System/Library/Tools/:$PATH

# Add our fonts path to fontconfig
export FONTCONFIG_PATH=/System/Library/Preferences
export FONTCONFIG_FILE=$FONTCONFIG_PATH/fonts.conf

# A system may come without any cursor theme, and X then shows its cursor
# font, which has one size only and so ignores the scale factor. libXcursor
# does not search /System, and XCURSOR_PATH replaces its built-in list, so the
# usual places are named again for themes installed there. What the user set
# stays.
export XCURSOR_PATH="${XCURSOR_PATH:-$HOME/.local/share/icons:$HOME/.icons:/System/Library/Icons:/usr/local/share/icons:/usr/pkg/share/icons:/usr/share/icons:/usr/share/pixmaps:/usr/X11R6/lib/X11/icons}"
export XCURSOR_THEME="${XCURSOR_THEME:-Gershwin}"

# File names are UTF-8. On NetBSD GNUstep takes them for Latin-1 unless it is
# told otherwise, whatever the locale says, and a name with other letters
# than ASCII is then shown wrong and written wrong. A value the user set
# stays.
if [ "$(uname -s)" = "NetBSD" ]; then
  export GNUSTEP_STRING_ENCODING="${GNUSTEP_STRING_ENCODING:-NSUTF8StringEncoding}"
fi

# Indicate Gershwin Desktop to tools like Fastfetch
export XDG_CURRENT_DESKTOP="Gershwin"

# VS Code (and VSCodium, Code - OSS) draw their own menu bar inside the window
# unless told to use the native one, and then never export their menu to the
# global menu bar; they also start dark. Give a user who has no settings yet
# the native menu and a light theme. An existing settings.json is never
# touched, so whatever the user chose stays.
for vscode in "code:Code" "codium:VSCodium" "code-oss:Code - OSS"; do
  command -v "${vscode%%:*}" >/dev/null 2>&1 || continue
  vscode_settings="${XDG_CONFIG_HOME:-$HOME/.config}/${vscode#*:}/User/settings.json"
  [ -e "$vscode_settings" ] && continue
  mkdir -p "$(dirname "$vscode_settings")" && cat > "$vscode_settings" <<'VSCODE_SETTINGS'
{
    "window.titleBarStyle": "native",
    "window.menuStyle": "native",
    "workbench.colorTheme": "Default Light Modern"
}
VSCODE_SETTINGS
done
unset vscode vscode_settings

# Allow users to access CUPS at http://localhost:631/admin/; TODO: Move in a suitable place
# Cannot run it like this here because e.g., on stock FreeBSD there is no sudo
# sudo usermod -aG lpadmin $USER

# LoginWindow.sh gives the session a low oom_score_adj so the kernel's OOM
# killer spares the desktop's core; this shell and everything it starts
# inherit it. A helper that is not part of that core is handed back to the
# kernel's normal choice (0), which needs no privilege. Called first thing in
# the subshell that starts the helper, where /proc/self is that subshell.
# Linux only, like the protection itself.
gershwin_not_core() {
  [ "$(uname -s)" = Linux ] || return 0
  echo 0 > /proc/self/oom_score_adj ||
    echo "Gershwin.sh: could not set oom_score_adj of $1 to 0; it shares the desktop's OOM protection." >&2
}

# Launch devmon automounter if it is available (udevil package on Devuan).
# The subshell is a foreground command, so this shell waits for it and reaps
# it, while devmon itself is reparented to init when that subshell exits. A
# trailing "&" here would make the subshell a child of the long-lived process
# this script becomes (see the note on gershwin-apply-settings below), and a
# child nobody waits for stays a zombie for the whole login.
# devmon passes its own default options, which include noexec, to udevil, so
# udevil.conf alone cannot let programs run from removable disks. nosuid and
# nodev stay, so setuid binaries and device nodes on such media are ignored.
if which devmon >/dev/null 2>&1; then
  (gershwin_not_core devmon; devmon --mount-options "nosuid,nodev,noatime" &)
fi

# D-Bus is required by Menu; only set up a session bus if none is there and
# Menu is on the $PATH.  gershwin-session inherits this environment for all
# supervised apps.
if which Menu >/dev/null 2>&1; then
  # The session bus keeps the desktop's protection from the OOM killer:
  # Menu cannot show any application's menu without it.
  if [ -z "$DBUS_SESSION_BUS_ADDRESS" ] ; then
    # NextBSD has no D-Bus package; the session bus is minibus there
    if [ "$(uname -s)" = "NextBSD" ]; then
      # minibus-launch prints no "export", and every program needs the address
      export $(minibus-launch)
    else
      # pkgsrc's dbus-launch (NetBSD) calls private functions of the real
      # libdbus, so it cannot start on Gershwin's own libdbus-1, which the
      # LD_LIBRARY_PATH from GNUstep.sh names first; the session bus is
      # minibus then as well
      session_bus=$(dbus-launch 2>/dev/null)
      if [ -n "$session_bus" ]; then
        export $session_bus
      else
        export $(minibus-launch)
      fi
      unset session_bus
    fi
  fi
fi

# The GTK/Qt menu modules (GTK_PATH, GTK_MODULES, QT_PLUGIN_PATH,
# QT_QPA_PLATFORMTHEME, GIO_EXTRA_MODULES) and the GTK title bar preload
# (LD_PRELOAD) are not exported here: they are native libraries, and a
# program of another operating system that inherited them (a Linux program
# on a BSD) would only get errors from its run-time linker. Filer adds
# them to each native application it launches, from its own
# ToolkitEnvironment.plist, and the shells of Terminal inherit them.

if [ -e /System/Library/Tools/SudoAskPass ] ; then
  export SUDO_ASKPASS=/System/Library/Tools/SudoAskPass
fi

# The preference panes apply a change live and save it to the user's
# defaults, but keyboard layout, pointer settings, screen blanking, backlight,
# CPU governor and display profiles are reset by a restart of the machine or
# the X server. Put the saved ones back now that the X server and the
# defaults are available; none of them needs the WindowManager, so the
# desktop is not held up while it runs. Its report goes to the session log.
#
# It runs inside a subshell that starts it in the background and returns at
# once: this script then execs into gershwin-session, which inherits every
# child it had left, and a supervisor that never waits for a child leaves its
# corpse behind as a zombie for the rest of the login. The subshell is waited
# for here (it is a foreground command), and the applier itself is reparented
# to init when that subshell exits, so init reaps it instead. A plain
# "gershwin-apply-settings &" is what produced the permanent zombie.
if which gershwin-apply-settings >/dev/null 2>&1; then
  ( gershwin_not_core gershwin-apply-settings; gershwin-apply-settings & )
fi

# Supervise the desktop apps: gershwin-session (the session supervisor)
# restarts any of them that exits and shuts them all down when this session
# ends. The app names are passed as arguments so the desktop composition
# stays configurable per flavor.
#
# Disabling the auto restart (for example while debugging a crash, so the
# supervisor does not immediately relaunch the crashed app and wipe the
# crash site):
#   kill -USR1 "$(pgrep -x gershwin-session)"      # disable auto restart
#   kill -USR2 "$(pgrep -x gershwin-session)"      # re-enable auto restart
# gershwin-session also exports its own pid in $GERSHWIN_SESSION_PID, so from
# inside a supervised app the equivalent is: kill -USR1 "$GERSHWIN_SESSION_PID".
# While auto restart is disabled, an app that exits is simply left down, so a
# developer can keep a broken instance stopped for inspection instead of it
# being respawned every quarter second.
#
# gs-crashd is the CrashReporter daemon: it watches for application crashes
# (cores in its inbox and in-process markers) and records analyzed reports.
# Running it under gershwin-session keeps it alive for the whole user session
# and auto-restarts it if it ever exits unexpectedly.
#
# networkmidid is the per-user network MIDI daemon: it shares the MIDI sessions
# the user set up in the MIDI pane with other computers on the network.
# Like gs-crashd it belongs to the session and is restarted with it.
# OpenBSD has no MIDI port layer for it yet: it would exit at once and be
# restarted again and again, so it is left out there.
NETWORKMIDID=networkmidid
if [ "$(uname -s)" = OpenBSD ]; then
  NETWORKMIDID=
fi
#
# Only names that resolve to something on the $PATH are handed to the
# supervisor. gershwin-session relaunches an app as soon as it exits, so
# supervising a name that is not installed means /usr/bin/env is forked
# several times a second for the whole session: it fails instantly, so every
# attempt leaves a zombie child behind and the supervisor burns CPU forever
# trying to start a program that is not there. A flavor that does not ship
# gs-crashd is the usual reason for such a name to be missing.
# The workspace application (the desktop, the Dock and the file viewers) is
# Filer unless the user picked another one; WorkspaceApplication.sh
# documents the setting.  It is exported, so that gershwin-session, Menu and
# everything else started in the session ask for the same program by the
# same name instead of assuming Filer.
GERSHWIN_WORKSPACE_APP=$(/System/Library/Scripts/WorkspaceApplication.sh)
export GERSHWIN_WORKSPACE_APP
GERSHWIN_SESSION_APPS=
for app in "$GERSHWIN_WORKSPACE_APP" Menu WindowManager gs-crashd $NETWORKMIDID; do
  if which "$app" >/dev/null 2>&1; then
    GERSHWIN_SESSION_APPS="$GERSHWIN_SESSION_APPS $app"
  else
    echo "Gershwin.sh: $app is not installed; not supervising it." >&2
  fi
done

# shellcheck disable=SC2086 # deliberate word splitting into a list of names
exec gershwin-session $GERSHWIN_SESSION_APPS
