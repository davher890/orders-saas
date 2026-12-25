package com.example.orders_app

import android.content.Context
import android.content.Intent
import android.media.RingtoneManager
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.print.PrintAttributes
import android.print.PrintManager
import android.view.WindowManager
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // See lib/staff/device_native.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orders_app/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "alert" -> {
                        alert()
                        result.success(null)
                    }
                    "keepAwake" -> {
                        keepAwake(call.arguments == true)
                        result.success(null)
                    }
                    "share" -> {
                        share(call.arguments as String)
                        result.success(null)
                    }
                    "print" -> {
                        print(call.arguments as String)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** The notification sound of the phone, which respects its volume and silent mode. */
    private fun alert() {
        val sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        if (sound != null) RingtoneManager.getRingtone(applicationContext, sound)?.play()

        @Suppress("DEPRECATION")
        val vibrator = getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator ?: return
        val pattern = longArrayOf(0, 200, 100, 200)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1))
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(pattern, -1)
        }
    }

    private fun keepAwake(on: Boolean) {
        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (on) window.addFlags(flag) else window.clearFlags(flag)
    }

    private fun share(text: String) {
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        startActivity(Intent.createChooser(send, null))
    }

    /** Kept until the system has read the page: nobody else holds it. */
    private var printing: WebView? = null

    private fun print(html: String) {
        val page = WebView(this)
        printing = page
        page.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView, url: String?) {
                val name = "QR"
                (getSystemService(Context.PRINT_SERVICE) as PrintManager).print(
                    name,
                    view.createPrintDocumentAdapter(name),
                    PrintAttributes.Builder().setMediaSize(PrintAttributes.MediaSize.ISO_A4).build()
                )
                printing = null
            }
        }
        page.loadDataWithBaseURL(null, html, "text/html", "utf-8", null)
    }
}
