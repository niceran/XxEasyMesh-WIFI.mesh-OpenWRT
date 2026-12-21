// XxEasyMesh <-> MediaTek closed-source driver compatibility shim.
// Registers hostapd.<ifname> ubus objects backed by iwinfo so the prebuilt
// xxeasymeshd HAL can read local BSS/client info and report it upstream.
// Required because mtwifi hostapd exposes only a global "hostapd" object
// and nl80211/iw is unavailable on this closed-source driver.
let libubus = require("ubus");
let uloop = require("uloop");
uloop.init();
let ubus = libubus.connect();

function make_iface(ifname) {
  return {
    get_status: {
      args: {},
      call: function(req) {
        let info = ubus.call("iwinfo", "info", { device: ifname });
        if (!info) return libubus.STATUS_NOT_FOUND;
        let freq = info.frequency || 0;
        return {
          ifname: ifname,
          ssid: info.ssid,
          bssid: info.bssid,
          freq: freq,
          channel: info.channel || 0,
          mode: (info.mode == "Master") ? "ap" : "sta",
          txpower: info.txpower || 0,
          band: (freq > 0 && freq < 3000) ? "2g" : "5g"
        };
      }
    },
    get_clients: {
      args: {},
      call: function(req) {
        let al = ubus.call("iwinfo", "assoclist", { device: ifname });
        let clients = {};
        if (al && al.results) {
          for (let c in al.results) {
            if (!c.mac) continue;
            clients[c.mac] = {
              authorized: !!c.authorized,
              auth: !!c.authenticated,
              assoc: true,
              signal: c.signal || 0,
              rssi: c.signal || 0,
              bytes: {
                rx: (c.rx && c.rx.bytes) || 0,
                tx: (c.tx && c.tx.bytes) || 0
              }
            };
          }
        }
        return { clients: clients };
      }
    }
  };
}

// MediaTek closed-source AP interfaces on this board.
ubus.publish("hostapd.ra0", make_iface("ra0"));
ubus.publish("hostapd.rax0", make_iface("rax0"));
print("xxeasymesh hostapd compat: published hostapd.ra0 + hostapd.rax0");
uloop.run();
