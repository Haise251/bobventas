package com.bobburgers.ventas

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)
		MethodChannel(
			flutterEngine.dartExecutor.binaryMessenger,
			"com.bobburgers.ventas/usb_permission"
		).setMethodCallHandler { call, result ->
			if (call.method != "requestUsbPermission") {
				result.notImplemented()
				return@setMethodCallHandler
			}

			val vendorId = call.argument<String>("vendorId")?.toIntOrNull()
			val productId = call.argument<String>("productId")?.toIntOrNull()
			val manager = getSystemService(Context.USB_SERVICE) as UsbManager
			val device = manager.deviceList.values.firstOrNull {
				it.vendorId == vendorId && it.productId == productId
			}

			if (device == null) {
				result.error("USB_DEVICE_NOT_FOUND", "Impresora USB no encontrada", null)
				return@setMethodCallHandler
			}
			if (manager.hasPermission(device)) {
				result.success(true)
				return@setMethodCallHandler
			}

			val action = "$packageName.USB_PERMISSION"
			val receiver = object : BroadcastReceiver() {
				override fun onReceive(context: Context, intent: Intent) {
					unregisterReceiver(this)
					result.success(
						intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
					)
				}
			}
			val filter = IntentFilter(action)
			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
				registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
			} else {
				registerReceiver(receiver, filter)
			}

			val flags = PendingIntent.FLAG_UPDATE_CURRENT or
				if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
					PendingIntent.FLAG_MUTABLE
				} else {
					0
				}
			val permissionIntent = PendingIntent.getBroadcast(
				this,
				device.deviceId,
				Intent(action).setPackage(packageName),
				flags
			)
			manager.requestPermission(device, permissionIntent)
		}
	}
}
