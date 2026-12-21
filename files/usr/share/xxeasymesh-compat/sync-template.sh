#!/bin/sh
# XxEasyMesh WiFi template -> real MediaTek radio synchronizer.
#
# The prebuilt xxeasymeshd writes the controller-pushed WiFi template into
# the generic "default_radio0/1" sections, but the closed-source mtwifi
# driver broadcasts from "default_MT7981_1_1/2". Those generic sections are
# not backed by a real netdev (ifname "0"), so the template never reaches
# the air. This daemon mirrors ssid/encryption/key from the managed template
# into the real radio sections and reloads only when something changed.
#
# Runs as a long-lived service started by /etc/init.d/xxeasymesh-compat.

LOG_TAG="xxem-sync"
INTERVAL="${XXEM_SYNC_INTERVAL:-30}"

# xxeasymesh-managed template sections (source of truth from controller)
readonly TPL_2G="default_radio0"
readonly TPL_5G="default_radio1"
# real mtwifi radio sections (what actually broadcasts)
readonly REAL_2G="default_MT7981_1_1"
readonly REAL_5G="default_MT7981_1_2"
readonly RADIO_2G="MT7981_1_1"
readonly RADIO_5G="MT7981_1_2"

log() { logger -t "$LOG_TAG" "$*"; }

uci_get() { uci -q get "wireless.$1.$2" 2>/dev/null; }

# Build a signature of the three fields that matter on a template section.
sig() {
	local s="$1"
	printf '%s|%s|%s' \
		"$(uci_get "$s" ssid)" \
		"$(uci_get "$s" encryption)" \
		"$(uci_get "$s" key)"
}

last_sig=""
first_run=1

sync_band() {
	local tpl="$1" real="$2" radio="$3" dev="$4" band="$5"
	local ssid enc key

	ssid="$(uci_get "$tpl" ssid)"
	enc="$(uci_get "$tpl" encryption)"
	key="$(uci_get "$tpl" key)"

	# Template not applied yet (no controller / no WSC M2) -> nothing to do.
	[ -n "$ssid" ] || return 0
	# Real section missing on this board -> skip instead of creating junk.
	uci -q get "wireless.$real" >/dev/null 2>&1 || return 0

	# Avoid needless wifi reloads: if real section already matches, leave it.
	[ "$(uci_get "$real" ssid)" = "$ssid" ] && \
	[ "$(uci_get "$real" encryption)" = "$enc" ] && \
	[ "$(uci_get "$real" key)" = "$key" ] && return 0

	uci set "wireless.$real.ssid=$ssid"
	uci set "wireless.$real.encryption=$enc"
	uci set "wireless.$real.key=$key"
	uci commit wireless

	# Closed-source driver can leave the netdev administratively down after
	# a hostapd restart; bring it back up explicitly.
	ubus call network.wireless down "{\"radio\":\"$radio\"}" >/dev/null 2>&1
	ubus call network.wireless up   "{\"radio\":\"$radio\"}" >/dev/null 2>&1
	ip link set "$dev" up >/dev/null 2>&1

	log "synced $band template -> $real (ssid=$ssid)"
}

log "started (interval=${INTERVAL}s)"

while :; do
	cur="$(sig "$TPL_2G")|$(sig "$TPL_5G")"

	# On boot, always reconcile once; afterwards only on template change.
	if [ "$first_run" -eq 1 ] || [ "$cur" != "$last_sig" ]; then
		sync_band "$TPL_2G" "$REAL_2G" "$RADIO_2G" "ra0"  "2.4G"
		sync_band "$TPL_5G" "$REAL_5G" "$RADIO_5G" "rax0" "5G"
		[ "$first_run" -eq 1 ] && log "initial template reconciliation done"
		last_sig="$cur"
		first_run=0
	fi

	sleep "$INTERVAL"
done
