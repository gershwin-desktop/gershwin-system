#!/bin/sh

# Redirect stdout and stderr to a fifo on Linux,
# making them accessible from a graphical session,
# without depending on nor failing in the presence of systemd
# if [ "$(uname -s)" = "Linux" ]; then
#     BOOTLOG_DIR=/var/log
#     BOOTLOG_FIFO=$BOOTLOG_DIR/LoginWindow.log.fifo
# 
#     [ -d "$BOOTLOG_DIR" ] || mkdir -p "$BOOTLOG_DIR"
#     [ -p "$BOOTLOG_FIFO" ] || { rm -f "$BOOTLOG_FIFO"; mkfifo "$BOOTLOG_FIFO"; }
# 
#     exec >"$BOOTLOG_FIFO" 2>&1
# fi

# /System/Library/Scripts/MountSystemImage.sh

. /System/Library/Makefiles/GNUstep.sh

export DISPLAY=:0

# Allow non-root users to power off, halt, and reboot the system. Menu's
# Restart... and Shut Down... run /sbin/shutdown, which is not setuid on
# NextBSD or FreeBSD. Set at every start, so a package upgrade that resets the
# mode is repaired by the next login window.
for bin in /sbin/poweroff /sbin/halt /sbin/reboot /sbin/shutdown; do [ -e "$bin" ] && chmod 5755 "$bin"; done

# Add our fonts path to fontconfig
export FONTCONFIG_PATH=/System/Library/Preferences
export FONTCONFIG_FILE=$FONTCONFIG_PATH/fonts.conf

# TODO: Proper GPU kernel module loading for FreeSBD; this is too simplistic
# https://github.com/nomadbsd/NomadBSD/blob/master/config/etc/rc.d/initgfx
# or better: "kldxref would create that list for devmatch"
sysctl dev.vgapci 2>/dev/null | grep 0x8086 && kldload /boot/modules/i915kms.ko
sysctl dev.vgapci 2>/dev/null | grep 0x1022 && kldload /boot/modules/amdgpu.ko
sysctl dev.vgapci 2>/dev/null | grep 0x10de && kldload /boot/modulesn/nvidia.ko

# Hand the boot splash over to the graphical session on the same virtual
# terminal.  LoginWindow starts Xorg on the plymouth VT (tty1, from
# console=tty1); the boot splash is shown there too.  Tell plymouth to quit
# while keeping the last splash frame on screen (--retain-splash): plymouth
# stops drawing but leaves the picture and yields the console/DRM master, so
# Xorg draws over it - no flash of text.  On systems without plymouth these
# calls are no-ops and LoginWindow behaves exactly as before.
if command -v plymouth >/dev/null 2>&1; then
    plymouth quit --retain-splash 2>/dev/null || true
    chvt 1 2>/dev/null || true
fi

# Keep the desktop usable when memory runs out. This is the one root step
# before any session exists, and it runs at every boot. Linux only for now:
# FreeBSD and NextBSD would use protect(1) (procctl PROC_SPROTECT, -i to
# inherit) and the vm.pageout_oom_seq sysctl, OpenBSD has no OOM killer to
# steer.
lw_warn() {
    echo "LoginWindow.sh: $*" >&2
    logger -t LoginWindow "$*"
}
if [ "$(uname -s)" = Linux ]; then
    # Thrashing protection: with the multi-gen LRU, a working set younger
    # than min_ttl_ms is never evicted; when the kernel cannot keep one
    # second of it in memory it invokes the OOM killer instead of paging
    # the desktop to a standstill (Documentation/admin-guide/mm/
    # multigen_lru.rst, "Thrashing prevention"). Bit 0 of "enabled" is the
    # main switch; a kernel without MGLRU has no such directory.
    lw_lru=/sys/kernel/mm/lru_gen
    if [ -e "$lw_lru/min_ttl_ms" ] && [ $(( $(cat "$lw_lru/enabled") & 1 )) -ne 0 ]; then
        echo 1000 > "$lw_lru/min_ttl_ms" ||
            lw_warn "could not write 1000 to $lw_lru/min_ttl_ms; the desktop may freeze instead of an app being killed when memory runs out"
    fi
    unset lw_lru

    # OOM protection: the OOM killer picks the process with the highest
    # badness, its size plus oom_score_adj thousandths of RAM. Only root
    # may lower the value, and doing so as root also lowers
    # oom_score_adj_min, the floor the unprivileged descendants may later
    # return to. The value is inherited across fork, exec and setuid, so
    # LoginWindow, the Xorg it starts and the user session all get it;
    # gershwin-session, Gershwin.sh and Workspace raise everything that is
    # not the desktop's core back to 0, so the biggest ordinary app is the
    # one that goes. -900 rather than -1000: a core process that itself
    # grows to nearly all of RAM can still be killed.
    echo -900 > /proc/self/oom_score_adj ||
        lw_warn "could not set oom_score_adj to -900; Xorg, Menu, Workspace and the WindowManager can be killed when memory runs out"
fi

exec LoginWindow
