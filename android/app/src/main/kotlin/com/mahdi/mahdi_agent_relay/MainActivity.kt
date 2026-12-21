package com.mahdi.mahdi_agent_relay
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
class MainActivity : FlutterActivity() {
  override fun configureFlutterEngine(engine: FlutterEngine) {
    super.configureFlutterEngine(engine)
    MethodChannel(engine.dartExecutor.binaryMessenger, "mahdi/relay").setMethodCallHandler { call, result ->
      when (call.method) {
        "filesDir" -> result.success(filesDir.absolutePath)
        "openUrl" -> {
          val url = call.argument<String>("url") ?: ""
          try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
            result.success(true)
          } catch (e: Exception) { result.success(false) }
        }
        "notify" -> {
          val title = call.argument<String>("title") ?: "وكلاء مهدي"
          val body = call.argument<String>("body") ?: ""
          val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
          if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(
            NotificationChannel("relay", "رسائل الوكلاء", NotificationManager.IMPORTANCE_HIGH))
          val n = NotificationCompat.Builder(this, "relay")
            .setSmallIcon(android.R.drawable.ic_dialog_email)
            .setContentTitle(title).setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH).setAutoCancel(true).build()
          nm.notify((System.currentTimeMillis() % 100000).toInt(), n)
          result.success(true)
        }
        else -> result.notImplemented()
      }
    }
  }
}
