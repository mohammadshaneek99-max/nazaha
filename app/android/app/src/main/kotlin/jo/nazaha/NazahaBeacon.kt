package jo.nazaha

import android.annotation.SuppressLint
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.content.Context
import android.os.ParcelUuid
import java.nio.ByteBuffer
import java.util.UUID

/**
 * Student beacon advertised from the native service, so it continues with the screen off.
 * Packed into a 128-bit service UUID; layout must match lib/core/ble.dart:
 *   4E 5A 01  code(2)  bleId(2)  battery(1)  flags(1)  00 00 00 00 00 00 00
 */
class NazahaBeacon(private val ctx: Context) {
    private var current: String? = null
    private val callback = object : AdvertiseCallback() {
        override fun onStartFailure(errorCode: Int) { current = null }
    }

    @SuppressLint("MissingPermission")
    fun advertise(code: Int, bleId: Int, battery: Int, flags: Int) {
        val bytes = ByteArray(16)
        bytes[0] = 0x4E; bytes[1] = 0x5A; bytes[2] = 0x01
        bytes[3] = ((code shr 8) and 0xFF).toByte(); bytes[4] = (code and 0xFF).toByte()
        bytes[5] = ((bleId shr 8) and 0xFF).toByte(); bytes[6] = (bleId and 0xFF).toByte()
        bytes[7] = battery.toByte(); bytes[8] = flags.toByte()
        val bb = ByteBuffer.wrap(bytes)
        val uuid = UUID(bb.long, bb.long)
        val key = uuid.toString()
        try {
            val adv = (ctx.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter?.bluetoothLeAdvertiser
            if (adv == null) { // Bluetooth is off: advertising has to start again once it is back
                current = null
                return
            }
            if (key == current) return
            adv.stopAdvertising(callback)
            val settings = AdvertiseSettings.Builder()
                .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_BALANCED)
                .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM)
                .setConnectable(false)
                .setTimeout(0)
                .build()
            val data = AdvertiseData.Builder()
                .setIncludeDeviceName(false)
                .addServiceUuid(ParcelUuid(uuid))
                .build()
            adv.startAdvertising(settings, data, callback)
            current = key
        } catch (_: Exception) {
            current = null
        }
    }

    @SuppressLint("MissingPermission")
    fun stop() {
        try {
            (ctx.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter?.bluetoothLeAdvertiser?.stopAdvertising(callback)
        } catch (_: Exception) {}
        current = null
    }
}
