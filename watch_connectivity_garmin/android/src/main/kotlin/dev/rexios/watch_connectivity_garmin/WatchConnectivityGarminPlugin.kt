package dev.rexios.watch_connectivity_garmin

import android.content.Context
import android.content.pm.PackageManager
import com.garmin.android.connectiq.ConnectIQ
import com.garmin.android.connectiq.ConnectIQ.ConnectIQListener
import com.garmin.android.connectiq.ConnectIQ.IQApplicationInfoListener
import com.garmin.android.connectiq.ConnectIQ.IQConnectType
import com.garmin.android.connectiq.ConnectIQ.IQSdkErrorStatus
import com.garmin.android.connectiq.IQApp
import com.garmin.android.connectiq.IQDevice
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread
import android.os.Handler
import android.os.Looper


/** WatchConnectivityGarminPlugin */
class WatchConnectivityGarminPlugin : FlutterPlugin, MethodCallHandler {
    private val channelName = "watch_connectivity_garmin"

    val messageHandler = StreamHandler()
    val contextHandler = StreamHandler()

    private lateinit var methodChannel: MethodChannel
    private lateinit var messageChannel: EventChannel
    private lateinit var contextChannel: EventChannel
    private lateinit var context: Context
    private lateinit var packageManager: PackageManager
    private lateinit var connectIQ: ConnectIQ
    private lateinit var iqApp: IQApp

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel = MethodChannel(flutterPluginBinding.binaryMessenger, "$channelName/methods")
        messageChannel = EventChannel(flutterPluginBinding.binaryMessenger, "$channelName/messages")
        contextChannel = EventChannel(flutterPluginBinding.binaryMessenger, "$channelName/context")

        methodChannel.setMethodCallHandler(this)
        messageChannel.setStreamHandler(messageHandler)
        contextChannel.setStreamHandler(contextHandler)

        context = flutterPluginBinding.applicationContext

        packageManager = context.packageManager
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel.setMethodCallHandler(null)
        messageChannel.setStreamHandler(null)
        contextChannel.setStreamHandler(null)
        connectIQ.shutdown(context)
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            // Getters
            "isSupported" -> isSupported(result)
            "isPaired" -> isPaired(result)
            "isReachable" -> isReachable(result)

            // Methods
            "initialize" -> initialize(call, result)
            "sendMessage" -> sendMessage(call, result)

            // Not implemented
            else -> result.notImplemented()
        }
    }

    private fun initialize(call: MethodCall, result: Result) {
        registeredDevices.clear()

        val applicationId = call.argument<String>("applicationId")!!
        iqApp = IQApp(applicationId)

        val connectTypeString = call.argument<String>("connectType")!!
        val connectType = IQConnectType.valueOf(connectTypeString)
        connectIQ = ConnectIQ.getInstance(context, connectType)
        connectIQ.initialize(
            context,
            call.argument<Boolean>("autoUI")!!,
            object : ConnectIQListener {
                override fun onSdkReady() {
                    listenForMessages()
                    result.success(null)
                }

                override fun onInitializeError(status: IQSdkErrorStatus?) {
                    result.error(status.toString(), "Unable to initialize Garmin SDK", null)
                }

                override fun onSdkShutDown() {}
            },
        )

        if (connectType == IQConnectType.TETHERED) {
            val adbPort = call.argument<Int>("adbPort")!!
            connectIQ.adbPort = adbPort
        }
    }

    private val registeredDevices = mutableSetOf<Long>()

    private fun listenForMessages() {
        val devices = connectIQ.knownDevices ?: listOf()

        for (device in devices) {
            val deviceId = device.deviceIdentifier
            if (!registeredDevices.contains(deviceId)) {
                try { connectIQ.registerForDeviceEvents(device) { _, _ -> } } catch(e: Exception) {}
                
                try { 
                    connectIQ.registerForAppEvents(device, iqApp) { _, _, data, msgStatus ->
                        if (msgStatus != ConnectIQ.IQMessageStatus.SUCCESS) return@registerForAppEvents
                        for (datum in data) {
                            val safeMap = HashMap<String, Any>()
                            if (datum is Map<*, *>) {
                                for ((k, v) in datum) {
                                    safeMap[k.toString()] = v ?: ""
                                }
                            } else {
                                safeMap["raw"] = datum.toString()
                            }
                            Handler(Looper.getMainLooper()).post { messageHandler.success(safeMap) }
                        }
                    }

                    // Only lock registration if Garmin Connect SDK successfully accepted the listener!
                    registeredDevices.add(deviceId)
                } catch(e: Exception) {
                    // Registration dropped because watch is asleep/initializing. 
                    // We will naturally retry registration on the next flutter PING/SCAN call!
                }
            }
        }
    }

    private fun getApplicationForDevice(device: IQDevice): IQApp? {
        var installedApp: IQApp? = null
        val latch = CountDownLatch(1)
        try {
            connectIQ.getApplicationInfo(
                iqApp.applicationId, device, object : IQApplicationInfoListener {
                    override fun onApplicationInfoReceived(app: IQApp?) {
                        installedApp = app
                        latch.countDown()
                    }

                    override fun onApplicationNotInstalled(p0: String?) {
                        latch.countDown()
                    }
                })
            latch.await(5, java.util.concurrent.TimeUnit.SECONDS)
        } catch (e: Exception) {
            // Drop silently if Garmin throws an exception internally
        }
        return installedApp
    }

    private fun isSupported(result: Result) {
        try {
            packageManager.getPackageInfo("com.garmin.android.apps.connectmobile", 0)
            result.success(true)
        } catch (e: PackageManager.NameNotFoundException) {
            result.success(false)
        }
    }

    private fun isPaired(result: Result) {
        listenForMessages()
        result.success(connectIQ.knownDevices?.isNotEmpty() ?: false)
    }

    private fun isReachable(result: Result) {
        listenForMessages()
        thread {
            for (device in connectIQ.knownDevices ?: listOf()) {
                val installedApp = getApplicationForDevice(device)
                if (installedApp != null) {
                    Handler(Looper.getMainLooper()).post { result.success(true) }
                    return@thread
                }
            }
            Handler(Looper.getMainLooper()).post { result.success(false) }
        }
    }


    private fun sendMessage(call: MethodCall, result: Result) {
        listenForMessages()
        val devices = connectIQ.knownDevices ?: listOf()

        thread {
            if (devices.isEmpty()) {
                Handler(Looper.getMainLooper()).post {
                    result.error("NO_DEVICES", "No Garmin devices are paired.", null)
                }
                return@thread
            }

            val latch = CountDownLatch(devices.count())
            val errors = mutableListOf<String>()
            for (device in devices) {
                try {
                    connectIQ.sendMessage(device, iqApp, call.arguments) { _, _, status ->
                        if (status != ConnectIQ.IQMessageStatus.SUCCESS) {
                            errors.add(status.name)
                        }
                        latch.countDown()
                    }
                } catch (e: Exception) {
                    errors.add(e.message ?: "Unknown Exception")
                    latch.countDown()
                }
            }

            latch.await(5, java.util.concurrent.TimeUnit.SECONDS)
            Handler(Looper.getMainLooper()).post {
                if (errors.isNotEmpty()) {
                    result.error("SEND_ERROR", errors.toString(), null)
                } else {
                    result.success(null)
                }
            }
        }
    }
}

class StreamHandler : EventChannel.StreamHandler {
    val sinks = mutableMapOf<String, EventChannel.EventSink>()

    override fun onListen(
        arguments: Any?, events: EventChannel.EventSink?
    ) {
        sinks[arguments?.toString() ?: "default"] = events!!
    }

    override fun onCancel(arguments: Any?) {
        val id = arguments?.toString() ?: "default"
        sinks.remove(id)
    }

    fun success(event: Any?) {
        for (sink in sinks.values) {
            sink.success(event)
        }
    }
}
