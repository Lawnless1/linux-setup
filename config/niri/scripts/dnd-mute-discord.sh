#!/usr/bin/env bash
# Mute Discord's audio while Noctalia's Do Not Disturb is on.
#
# Noctalia's DND only silences Noctalia's own notification sound; Discord
# plays its message ping on its own audio stream, and Noctalia has no DND
# hook. So this follows `pactl subscribe` (new streams are muted instantly)
# and polls the DND state every POLL seconds.
#
# Calls stay audible: nothing is muted while Discord holds the mic.
# Discord opens a new stream per ping and PipeWire's stream-restore carries
# the mute over to it, so the mute is per app, not per stream. STATE marks
# that this script did the muting, so a mute you set yourself is left alone.
#
# Started by niri (spawn-at-startup).

POLL=2
STATE="${XDG_RUNTIME_DIR:-/tmp}/dnd-mute-discord.muted"

DISCORD='(.properties["application.process.binary"] // .properties["application.name"] // "")
         | ascii_downcase | test("discord")'

sync_mute() {
    local want=0 id mute
    if [ "$(noctalia msg notification-dnd-status 2>/dev/null)" = on ] &&
        ! pactl -f json list source-outputs 2>/dev/null |
            jq -e "any(.[]; $DISCORD)" >/dev/null; then
        want=1
    fi

    pactl -f json list sink-inputs 2>/dev/null |
        jq -r ".[] | select($DISCORD) | \"\(.index) \(.mute)\"" |
        while read -r id mute; do
            if [ "$want" = 1 ] && [ "$mute" = false ]; then
                pactl set-sink-input-mute "$id" 1 && touch "$STATE"
            elif [ "$want" = 0 ] && [ -e "$STATE" ] && [ "$mute" = true ]; then
                # The flag stays until a stream is actually unmuted: with no
                # Discord stream open, the restored mute would still apply.
                pactl set-sink-input-mute "$id" 0 && rm -f "$STATE"
            fi
        done
}

while :; do
    sync_mute
    # Re-sync on stream add/remove, or every POLL seconds for DND changes.
    pactl subscribe 2>/dev/null | while :; do
        read -r -t "$POLL" line
        rc=$?
        [ "$rc" -ne 0 ] && [ "$rc" -le 128 ] && break  # pactl exited
        case "$line" in
            *"on sink-input"* | *"on source-output"* | "") sync_mute ;;
        esac
    done
    sleep "$POLL"  # pipewire restarted; resubscribe
done
