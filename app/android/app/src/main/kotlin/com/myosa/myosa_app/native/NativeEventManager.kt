package com.myosa.myosa_app.native

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicBoolean

/**
 * NativeEventManager — semua EventChannel (streaming status perangkat).
 * Data berasal dari callback sistem Android, bukan data karangan.
 */
object NativeEventManager {

    const val NETWORK_CHANNEL = "myosa/native/network"
    const val SENSOR_CHANNEL = "myosa/native/sensors"

    // ------------------------------------------------------------ jaringan

    class NetworkHandler(private val ctx: Context) : EventChannel.StreamHandler {
        private var cm: ConnectivityManager? = null
        private var cb: ConnectivityManager.NetworkCallback? = null
        private var sink: EventChannel.EventSink? = null

        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            sink = events
            val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            this.cm = cm
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) = emit()
                override fun onLost(network: Network) = emit()
                override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = emit()
            }
            this.cb = cb
            try {
                cm.registerNetworkCallback(NetworkRequest.Builder().build(), cb)
            } catch (_: Exception) {}
            emit()
        }

        /**
         * Pengiriman ke Dart WAJIB di main thread. Callback ConnectivityManager
         * datang dari thread lain; memanggil sink dari sana bisa membuat proses
         * mati (force close) saat tab HP dibuka.
         */
        private fun emit() {
            val handler = android.os.Handler(android.os.Looper.getMainLooper())
            handler.post {
                val s = sink ?: return@post
                val cm = cm ?: return@post
                try {
                    val caps = cm.activeNetwork?.let { cm.getNetworkCapabilities(it) }
                    val o = JSONObject()
                    o.put("connected", caps != null)
                    o.put("wifi", caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true)
                    o.put("cellular", caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true)
                    o.put("vpn", caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true)
                    o.put("metered", caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == false)
                    o.put("down_kbps", caps?.linkDownstreamBandwidthKbps ?: 0)
                    o.put("up_kbps", caps?.linkUpstreamBandwidthKbps ?: 0)
                    s.success(o.toString())
                } catch (e: Exception) {
                    try { s.error("E_NET", e.message, null) } catch (_: Exception) {}
                }
            }
        }

        override fun onCancel(arguments: Any?) {
            cb?.let { try { cm?.unregisterNetworkCallback(it) } catch (_: Exception) {} }
            cb = null
            sink = null
        }
    }

    // ------------------------------------------------------------ sensor

    /**
     * Aliran sensor gabungan (accelerometer, gyroscope, proximity, light, magnetik).
     * Hanya sensor yang benar-benar ada di perangkat yang didaftarkan.
     */
    class SensorHandler(ctx: Context) : EventChannel.StreamHandler, SensorEventListener {
        private val sm = ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        private var sink: EventChannel.EventSink? = null
        private val active = AtomicBoolean(false)
        private val main = android.os.Handler(android.os.Looper.getMainLooper())
        private var lastEmit = 0L

        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            sink = events
            active.set(true)
            for (t in listOf(Sensor.TYPE_ACCELEROMETER, Sensor.TYPE_GYROSCOPE,
                Sensor.TYPE_PROXIMITY, Sensor.TYPE_LIGHT, Sensor.TYPE_MAGNETIC_FIELD)) {
                try {
                    sm.getDefaultSensor(t)?.let {
                        sm.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
                    }
                } catch (_: Exception) {
                    // sensor tertentu bisa tidak tersedia; lanjut ke sensor lain
                }
            }
        }

        override fun onSensorChanged(e: SensorEvent) {
            if (!active.get()) return
            // Sensor mengirim ratusan event/detik; UI cukup ~10/detik.
            val now = android.os.SystemClock.elapsedRealtime()
            if (now - lastEmit < 100) return
            lastEmit = now
            val values = JSONArray()
            for (v in e.values) values.put(v.toDouble())
            val payload = JSONObject()
                .put("type", e.sensor.type)
                .put("name", SensorManagerModule.typeName(e.sensor.type))
                .put("values", values)
                .put("timestamp_ns", e.timestamp)
                .toString()
            // EventSink hanya boleh dipanggil dari main thread.
            main.post {
                try {
                    sink?.success(payload)
                } catch (_: Exception) {
                }
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

        override fun onCancel(arguments: Any?) {
            active.set(false)
            try { sm.unregisterListener(this) } catch (_: Exception) {}
            sink = null
        }
    }
}
