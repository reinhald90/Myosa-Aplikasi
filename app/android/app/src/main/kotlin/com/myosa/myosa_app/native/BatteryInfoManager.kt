package com.myosa.myosa_app.native

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import org.json.JSONObject

/** BatteryInfoManager — status baterai dari BatteryManager / siaran sistem. */
object BatteryInfoManager {

    fun read(ctx: Context): JSONObject {
        val o = JSONObject()
        val bm = ctx.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        o.put("level", bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY))
        val intent = ctx.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        if (intent != null) {
            val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
            o.put("charging", status == BatteryManager.BATTERY_STATUS_CHARGING ||
                status == BatteryManager.BATTERY_STATUS_FULL)
            o.put("plugged", intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0)
            o.put("temperature_c", intent.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) / 10.0)
            o.put("health", intent.getIntExtra(BatteryManager.EXTRA_HEALTH, -1))
            o.put("voltage_mv", intent.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1))
        }
        if (Build.VERSION.SDK_INT >= 21) {
            o.put("current_ua", bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW))
            o.put("charge_counter", bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER))
        }
        return o
    }
}
