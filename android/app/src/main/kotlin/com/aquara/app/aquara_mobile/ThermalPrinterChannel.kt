package com.aquara.app.aquara_mobile

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

internal class ThermalPrinterChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "samudera/thermal_printer")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var pendingPermission: MethodChannel.Result? = null
    private var active: Job? = null

    private class Job(val result: MethodChannel.Result) {
        var socket: BluetoothSocket? = null
        var stopped = false
        lateinit var deadline: Runnable
    }

    init { channel.setMethodCallHandler(::handle) }

    private fun hasPermission() = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
        activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "paired" -> {
                if (hasPermission()) listPaired(result)
                else if (pendingPermission != null) result.fail("busy")
                else {
                    pendingPermission = result
                    activity.requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), REQUEST_CONNECT)
                }
            }
            "send" -> send(call.argument<String>("address"), call.argument<ByteArray>("bytes"), result)
            "cancel" -> {
                active?.let { stop(it, "cancelled") }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun permissionResult(requestCode: Int, grants: IntArray) {
        if (requestCode != REQUEST_CONNECT) return
        val result = pendingPermission ?: return
        pendingPermission = null
        if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) listPaired(result)
        else result.fail("permission")
    }

    private fun paired(): Set<BluetoothDevice> {
        if (!hasPermission()) throw PrinterError("permission")
        val adapter = activity.getSystemService(BluetoothManager::class.java)?.adapter
            ?: throw PrinterError("unsupported")
        if (!adapter.isEnabled) throw PrinterError("off")
        return adapter.bondedDevices.filter { it.type != BluetoothDevice.DEVICE_TYPE_LE }.toSet()
    }

    private fun listPaired(result: MethodChannel.Result) {
        try {
            result.success(paired().map {
                mapOf("name" to (it.name?.takeIf { name -> name.isNotBlank() } ?: "Perangkat Bluetooth"),
                    "address" to it.address)
            }.sortedBy { it["name"] })
        } catch (error: PrinterError) {
            result.fail(error.code)
        } catch (_: SecurityException) {
            result.fail("permission")
        }
    }

    private fun send(address: String?, bytes: ByteArray?, result: MethodChannel.Result) {
        if (active != null) return result.fail("busy")
        if (address == null || bytes == null || bytes.isEmpty() || bytes.size > 32768) return result.fail("invalid")
        val job = Job(result)
        active = job
        job.deadline = Runnable { stop(job, "timeout") }
        main.postDelayed(job.deadline, 15000)
        worker.execute {
            var code: String? = null
            try {
                val device = paired().firstOrNull { it.address == address } ?: throw PrinterError("not_paired")
                device.createRfcommSocketToServiceRecord(SPP_UUID).use { socket ->
                    synchronized(job) {
                        if (job.stopped) throw PrinterError("cancelled")
                        job.socket = socket
                    }
                    socket.connect()
                    synchronized(job) { if (job.stopped) throw PrinterError("cancelled") }
                    socket.outputStream.apply { write(bytes); flush() }
                }
            } catch (error: PrinterError) {
                code = error.code
            } catch (_: SecurityException) {
                code = "permission"
            } catch (_: IOException) {
                code = "connection"
            } catch (_: RuntimeException) {
                code = "connection"
            } finally {
                bytes.fill(0)
                main.post {
                    main.removeCallbacks(job.deadline)
                    if (active === job) active = null
                    if (!job.stopped) {
                        val failure = code
                        if (failure == null) result.success(null) else result.fail(failure)
                    }
                }
            }
        }
    }

    private fun stop(job: Job, code: String) {
        val socket = synchronized(job) {
            if (job.stopped) return
            job.stopped = true
            job.socket
        }
        main.removeCallbacks(job.deadline)
        // Closing from another thread aborts a blocked connect or write.
        if (socket != null) Thread { runCatching { socket.close() } }.start()
        job.result.fail(code)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pendingPermission?.fail("cancelled")
        pendingPermission = null
        active?.let { stop(it, "cancelled") }
        worker.shutdown()
    }

    private class PrinterError(val code: String) : Exception()
    private fun MethodChannel.Result.fail(code: String) = error(code, null, null)

    private companion object {
        const val REQUEST_CONNECT = 9021
        val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805f9b34fb")
    }
}