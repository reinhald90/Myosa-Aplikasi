package com.myosa.myosa_app.native

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import org.json.JSONObject

/** SensorManager Android: daftar sensor dan pembacaan satu nilai (dengan batas waktu). */
object SensorManagerModule {

    fun typeName(type: Int): String = when (type) {
        Sensor.TYPE_ACCELEROMETER -> "accelerometer"
        Sensor.TYPE_GYROSCOPE -> "gyroscope"
        Sensor.TYPE_PROXIMITY -> "proximity"
        Sensor.TYPE_LIGHT -> "light"
        Sensor.TYPE_MAGNETIC_FIELD -> "magnetometer"
        Sensor.TYPE_PRESSURE -> "pressure"
        Sensor.TYPE_GRAVITY -> "gravity"
        Sensor.TYPE_ROTATION_VECTOR -> "rotation"
        Sensor.TYPE_STEP_COUNTER -> "step_counter"
        Sensor.TYPE_AMBIENT_TEMPERATURE -> "temperature"
        Sensor.TYPE_RELATIVE_HUMIDITY -> "humidity"
        else -> "other($type)"
    }

    fun list(ctx: Context): JSONArray {
        val sm = ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val arr = JSONArray()
        for (s in sm.getSensorList(Sensor.TYPE_ALL)) {
            arr.put(JSONObject()
                .put("name", s.name)
                .put("vendor", s.vendor)
                .put("type", s.type)
                .put("type_name", typeName(s.type))
                .put("version", s.version))
        }
        return arr
    }

    /** Baca satu nilai sensor (maks tunggu [timeoutMs]). */
    fun read(ctx: Context, type: Int, timeoutMs: Long, callback: (JSONObject) -> Unit) {
        val sm = ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val sensor = sm.getDefaultSensor(type)
        if (sensor == null) {
            callback(JSONObject().put("ok", false)
                .put("error", "sensor ${typeName(type)} tidak tersedia di perangkat ini"))
            return
        }
        val handler = Handler(Looper.getMainLooper())
        var done = false
        val listener = object : SensorEventListener {
            override fun onSensorChanged(e: SensorEvent) {
                if (done) return
                done = true
                sm.unregisterListener(this)
                handler.removeCallbacksAndMessages(null)
                val values = JSONArray()
                for (v in e.values) values.put(v.toDouble())
                callback(JSONObject().put("ok", true).put("type_name", typeName(type))
                    .put("values", values).put("timestamp_ns", e.timestamp))
            }

            override fun onAccuracyChanged(s: Sensor?, accuracy: Int) {}
        }
        sm.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_NORMAL)
        handler.postDelayed({
            if (!done) {
                done = true
                sm.unregisterListener(listener)
                callback(JSONObject().put("ok", false)
                    .put("error", "sensor tidak mengirim data dalam ${timeoutMs}ms"))
            }
        }, timeoutMs.coerceIn(500, 10000))
    }
}
