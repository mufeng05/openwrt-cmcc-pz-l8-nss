#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# ledoff - turn off all LEDs according to a daily time window.
#
# UCI config (ledoff.main):
#   enabled      master switch: 1 = system default LED state (default),
#                0 = turn off all LEDs immediately and ignore the schedule
#   disable_led  enable the LED-off window (only used when enabled=1)
#   start_time   HH:MM (default 00:00)
#   end_time     HH:MM (default 07:00)
#
#   start == end  -> all day (keep LEDs off permanently)
#   start > end   -> window crosses midnight (e.g. 22:00 - 07:00)

LEDS_DIR=/sys/class/leds
STATE_DIR=/var/run/ledoff
STATE_FILE="$STATE_DIR/state"
PON_FLAG="$STATE_DIR/pon_leds_stopped"
POLL_INTERVAL=5

log() {
	logger -t ledoff "$@"
}

# HH:MM -> minutes since midnight; fails on invalid input.
time_to_min() {
	local t="$1" h m
	case "$t" in
	[0-9]:[0-5][0-9]|[0-1][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) ;;
	*) return 1 ;;
	esac
	h="${t%%:*}"
	m="${t##*:}"
	h="${h#0}"; [ -n "$h" ] || h=0
	m="${m#0}"; [ -n "$m" ] || m=0
	echo $((h * 60 + m))
}

now_min() {
	local h m
	h="$(date +%H)"
	m="$(date +%M)"
	h="${h#0}"; [ -n "$h" ] || h=0
	m="${m#0}"; [ -n "$m" ] || m=0
	echo $((h * 60 + m))
}

in_window() {
	local start end now
	start="$(time_to_min "$1")" || return 1
	end="$(time_to_min "$2")" || return 1
	now="$(now_min)"
	if [ "$start" -eq "$end" ]; then
		return 0
	elif [ "$start" -lt "$end" ]; then
		[ "$now" -ge "$start" ] && [ "$now" -lt "$end" ]
	else
		[ "$now" -ge "$start" ] || [ "$now" -lt "$end" ]
	fi
}

active_trigger() {
	sed -n 's/^.*\[\(.*\)\].*$/\1/p' "$1/trigger" 2>/dev/null
}

# All LEDs on the current firmware use standard sysfs polarity:
#   brightness 1 = ON, brightness 0 = OFF.
# Older firmware inverted the RTL8221B PHY LED (sysfs name contains "mdio",
# e.g. "4f4329118.mdio:06:blue:lan"), but the kernel LED polarity fix is
# present in current builds, so no per-LED inversion is needed any more.
off_brightness() {
	echo 0
}

# Save the LED state before the first time we turn it off.
# Fields separated by '|' (LED names may contain ':' but never '|').
save_led_state() {
	local led="$1" d="$LEDS_DIR/$1"
	local trig bright delay_on delay_off device_name link rx tx

	trig="$(active_trigger "$d")"
	[ -n "$trig" ] || trig=none
	bright="$(cat "$d/brightness" 2>/dev/null)"
	delay_on="$(cat "$d/delay_on" 2>/dev/null)"
	delay_off="$(cat "$d/delay_off" 2>/dev/null)"
	device_name="$(cat "$d/device_name" 2>/dev/null)"
	link="$(cat "$d/link" 2>/dev/null)"
	rx="$(cat "$d/rx" 2>/dev/null)"
	tx="$(cat "$d/tx" 2>/dev/null)"
	printf '%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
		"$led" "$trig" "$bright" "$delay_on" "$delay_off" \
		"$device_name" "$link" "$rx" "$tx" >> "$STATE_FILE"
}

off_led() {
	local led="$1" d="$LEDS_DIR/$1"
	local cur_trig offval

	[ -d "$d" ] || return 0
	[ -e "$d/brightness" ] || return 0

	if ! grep -Fq "${led}|" "$STATE_FILE" 2>/dev/null; then
		save_led_state "$led"
	fi

	offval="$(off_brightness "$led")"

	cur_trig="$(cat "$d/trigger" 2>/dev/null)"
	case "$cur_trig" in
	*"[none]"*)
		# Always issue the write, even if sysfs brightness already reads the
		# off value. The RTL8221B PHY LED engine can drive the physical LAN1
		# lamp on link-up while leaving brightness stale at 0; only an actual
		# brightness write switches the LED core out of that hardware mode.
		# LED brightness is a hardware register, not flash, so this is safe.
		echo "$offval" > "$d/brightness" 2>/dev/null
		;;
	*)
		echo none > "$d/trigger" 2>/dev/null
		echo "$offval" > "$d/brightness" 2>/dev/null
		;;
	esac
}

apply_off() {
	local d led

	[ -d "$LEDS_DIR" ] || return 0
	mkdir -p "$STATE_DIR"
	[ -e "$STATE_FILE" ] || : > "$STATE_FILE"

	# /usr/share/rtl9617c/pon-leds.uc keeps rewriting the PON panel LEDs.
	# Stop that daemon while the LEDs are forced off; restore_all() starts
	# it again, which also re-initialises the PON/WLAN LEDs properly.
	if [ -x /etc/init.d/pon-leds ] && [ ! -e "$PON_FLAG" ]; then
		/etc/init.d/pon-leds stop >/dev/null 2>&1
		: > "$PON_FLAG"
	fi

	for d in "$LEDS_DIR"/*; do
		[ -d "$d" ] || continue
		led="${d##*/}"
		off_led "$led"
	done
}

restore_led() {
	local led="$1" trig="$2" bright="$3" delay_on="$4" delay_off="$5"
	local device_name="$6" link="$7" rx="$8" tx="$9"
	local d="$LEDS_DIR/$led"

	[ -d "$d" ] || return 0

	if [ -n "$trig" ] && [ "$trig" != "none" ]; then
		echo "$trig" > "$d/trigger" 2>/dev/null
		case "$trig" in
		timer|oneshot)
			[ -n "$delay_on" ] && [ -e "$d/delay_on" ] && \
				echo "$delay_on" > "$d/delay_on" 2>/dev/null
			[ -n "$delay_off" ] && [ -e "$d/delay_off" ] && \
				echo "$delay_off" > "$d/delay_off" 2>/dev/null
			;;
		netdev)
			[ -n "$device_name" ] && [ -e "$d/device_name" ] && \
				echo "$device_name" > "$d/device_name" 2>/dev/null
			[ -n "$link" ] && [ -e "$d/link" ] && \
				echo "$link" > "$d/link" 2>/dev/null
			[ -n "$rx" ] && [ -e "$d/rx" ] && \
				echo "$rx" > "$d/rx" 2>/dev/null
			[ -n "$tx" ] && [ -e "$d/tx" ] && \
				echo "$tx" > "$d/tx" 2>/dev/null
			;;
		esac
	else
		echo none > "$d/trigger" 2>/dev/null
		[ -n "$bright" ] && [ -e "$d/brightness" ] && \
			echo "$bright" > "$d/brightness" 2>/dev/null
	fi
}

# The RTL8221B 2.5G PHY jack LED (sysfs name contains "mdio", e.g.
# "4f4329118.mdio:06:blue:lan") does NOT follow link by itself: it keeps the
# last brightness written even after the cable is unplugged. Mirror the PHY's
# own netdev link state onto it so it lights only while a cable is connected.
# The LED belongs to the physical port lan1 regardless of how that port is
# configured (WAN or LAN/br-lan), so always read lan1's carrier - never the
# logical "wan" interface, which may point to a different port. On other
# devices these LEDs do not exist and the loop simply does nothing.
sync_lan_led_to_link() {
	local d carrier=
	[ -e /sys/class/net/lan1/carrier ] || return 0
	carrier="$(cat /sys/class/net/lan1/carrier 2>/dev/null)"
	[ -n "$carrier" ] || return 0
	for d in "$LEDS_DIR"/*mdio:* "$LEDS_DIR"/*MDIO:*; do
		[ -e "$d/brightness" ] || continue
		[ "$(cat "$d/brightness" 2>/dev/null)" = "$carrier" ] || \
			echo "$carrier" > "$d/brightness" 2>/dev/null
	done
}

restore_all() {
	local led trig bright delay_on delay_off device_name link rx tx
	local had_state=0 had_pon=0

	if [ -e "$STATE_FILE" ]; then
		had_state=1
		while IFS='|' read -r led trig bright delay_on delay_off \
			device_name link rx tx; do
			[ -n "$led" ] || continue
			restore_led "$led" "$trig" "$bright" "$delay_on" "$delay_off" \
				"$device_name" "$link" "$rx" "$tx"
		done < "$STATE_FILE"
		rm -f "$STATE_FILE"
	fi

	if [ -e "$PON_FLAG" ]; then
		had_pon=1
		rm -f "$PON_FLAG"
	fi

	if [ "$had_state" = "1" ]; then
		# Re-apply the system LED configuration (netdev triggers etc.),
		# in case a referenced interface was not present while restoring.
		[ -x /etc/init.d/led ] && /etc/init.d/led restart >/dev/null 2>&1
	fi

	if [ "$had_pon" = "1" ] && [ -x /etc/init.d/pon-leds ]; then
		/etc/init.d/pon-leds start >/dev/null 2>&1
	fi
}

daemon() {
	local enabled disable start_time end_time
	local state prev_state=

	trap 'restore_all; exit 0' INT TERM

	while :; do
		enabled="$(uci -q get ledoff.main.enabled)"
		disable="$(uci -q get ledoff.main.disable_led)"
		start_time="$(uci -q get ledoff.main.start_time)"
		end_time="$(uci -q get ledoff.main.end_time)"
		[ -n "$enabled" ] || enabled=1
		[ -n "$disable" ] || disable=0
		[ -n "$start_time" ] || start_time=00:00
		[ -n "$end_time" ] || end_time=07:00

		if [ "$enabled" != "1" ]; then
			# Master switch off: close everything all day, ignore schedule.
			state=off
			apply_off
		elif [ "$disable" = "1" ] && in_window "$start_time" "$end_time"; then
			state=off
			apply_off
		else
			state=on
			restore_all
			# RTL8221B PHY jack LED does not track link on its own; mirror
			# the WAN link state so it is off when no cable is plugged in.
			sync_lan_led_to_link
		fi

		if [ "$state" != "$prev_state" ]; then
			if [ -n "$prev_state" ]; then
				if [ "$state" = "off" ]; then
					if [ "$enabled" != "1" ]; then
						log "LEDs off (master switch off)"
					else
						log "LEDs off (window ${start_time}-${end_time})"
					fi
				else
					log "LEDs restored"
				fi
			fi
			prev_state="$state"
		fi

		sleep "$POLL_INTERVAL"
	done
}

case "$1" in
daemon)
	daemon
	;;
restore)
	restore_all
	;;
*)
	echo "Usage: $0 daemon|restore" >&2
	exit 1
	;;
esac
