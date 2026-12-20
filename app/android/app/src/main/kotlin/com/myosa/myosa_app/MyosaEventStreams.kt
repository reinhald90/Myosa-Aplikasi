package com.myosa.myosa_app

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.flutter.plugin.common.EventChannel
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Aliran data langsung (EventChannel) untuk pemantauan jaringan dan sensor.
 * Semua event berasal dari sistem Android, bukan data karangan.
 */
class MyosaEventStreams {

    companion object {
        const val NETWORK_CHANNEL = "myosa/native/network"
        const val SENSOR_CHANNEL = "myosa/native/sensors"
    }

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

        private fun emit() {
            val s = sink ?: return
            val cm = cm ?: return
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

        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            sink = events
            active.set(true)
            for (t in listOf(Sensor.TYPE_ACCELEROMETER, Sensor.TYPE_GYROSCOPE,
                Sensor.TYPE_PROXIMITY, Sensor.TYPE_LIGHT, Sensor.TYPE_MAGNETIC_FIELD)) {
                sm.getDefaultSensor(t)?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
            }
        }

        override fun onSensorChanged(e: SensorEvent) {
            if (!active.get()) return
            val values = org.json.JSONArray()
            for (v in e.values) values.put(v.toDouble())
            sink?.success(JSONObject()
                .put("type", e.sensor.type)
                .put("name", MyosaAndroidBridge.sensorTypeName(e.sensor.type))
                .put("values", values)
                .put("timestamp_ns", e.timestamp)
                .toString())
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

        override fun onCancel(arguments: Any?) {
            active.set(false)
            sm.unregisterListener(this)
            sink = null
        }
    }
}
