#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# WorkspaceApplication.sh - print the name of the workspace application the
# desktop session runs: the desktop, the Dock and the file viewers.
#
# One setting picks it, the GershwinWorkspaceApplication key of the user's
# global defaults:
#
#   defaults write NSGlobalDomain GershwinWorkspaceApplication Workspace
#   defaults delete NSGlobalDomain GershwinWorkspaceApplication   # back to Filer
#
# It takes effect at the next login.  The GERSHWIN_WORKSPACE_APP environment
# variable, when set, wins over the key (Gershwin.sh exports what this script
# prints under that name, so everything started in the session sees the same
# choice).  Without either, or when the named program is not installed, the
# answer is Filer.
#
# Gershwin.sh and gershwin-nested-session use this script; Menu and
# gershwin-session read GERSHWIN_WORKSPACE_APP.

KEY=GershwinWorkspaceApplication

# The session sources GNUstep.sh first; a developer's shell may not have.
PATH=$PATH:/System/Library/Tools

# Repositories are updated one at a time, so this script can arrive on a
# computer that has only Workspace, the predecessor, so far.  Naming a program
# that is not there would leave the session without a desktop.
DEFAULT_APP=Filer
if ! command -v Filer >/dev/null 2>&1 && command -v Workspace >/dev/null 2>&1; then
  DEFAULT_APP=Workspace
fi

app=${GERSHWIN_WORKSPACE_APP:-}
if [ -z "$app" ] && command -v defaults >/dev/null 2>&1; then
  # "defaults read" prints the domain and the key before the value.
  app=$(defaults read NSGlobalDomain "$KEY" 2>/dev/null)
  app=${app#"NSGlobalDomain $KEY "}
fi

# A program name, never a path, an option or anything a shell would expand.
case $app in
  "" | *[!A-Za-z0-9._-]* | .* | -*)
    [ -n "$app" ] && echo "WorkspaceApplication.sh: \"$app\" is not a program name; using $DEFAULT_APP." >&2
    app=$DEFAULT_APP
    ;;
esac

if [ "$app" != "$DEFAULT_APP" ] && ! command -v "$app" >/dev/null 2>&1; then
  echo "WorkspaceApplication.sh: $app is not installed; using $DEFAULT_APP." >&2
  app=$DEFAULT_APP
fi

printf '%s\n' "$app"
