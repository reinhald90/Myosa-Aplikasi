package com.myosa.myosa_app.native

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import org.json.JSONArray
import org.json.JSONObject

/** NetworkManager — status koneksi dan Wi-Fi lewat ConnectivityManager. */
object NetworkManager {

    fun read(ctx: Context): JSONObject {
        val o = JSONObject()
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val active = cm.activeNetwork
        val caps = if (active != null) cm.getNetworkCapabilities(active) else null
        o.put("connected", caps != null)
        val types = JSONArray()
        if (caps != null) {
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) types.put("wifi")
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) types.put("cellular")
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)) types.put("ethernet")
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) types.put("vpn")
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_BLUETOOTH)) types.put("bluetooth")
            o.put("internet_capability", caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET))
            o.put("validated", caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED))
            o.put("metered", !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
            o.put("downstream_kbps", caps.linkDownstreamBandwidthKbps)
            o.put("upstream_kbps", caps.linkUpstreamBandwidthKbps)
        }
        o.put("types", types)

        // SSID Wi-Fi hanya bisa dibaca dengan izin lokasi (batasan Android 8.1+).
        @Suppress("DEPRECATION")
        val wifi = ctx.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        if (PermissionManager.granted(ctx, PermissionManager.FINE_LOCATION) ||
            PermissionManager.granted(ctx, PermissionManager.COARSE_LOCATION)) {
            @Suppress("DEPRECATION")
            val info = wifi.connectionInfo
            o.put("wifi_ssid", info?.ssid ?: "")
            o.put("wifi_rssi", info?.rssi ?: 0)
            o.put("wifi_link_mbps", info?.linkSpeed ?: 0)
        } else {
            o.put("wifi_ssid", "")
            o.put("wifi_note", "SSID butuh izin lokasi (batasan Android)")
        }
        return o
    }
}
