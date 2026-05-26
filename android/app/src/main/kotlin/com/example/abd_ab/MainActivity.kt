package com.example.abd_ab

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.OutputStream

class MainActivity : FlutterActivity() {
    private val mediaSaverChannelName = "rizq/native_media_saver"
    private val notificationsChannelName = "rizq/notifications"

    private val notificationChannelId = "rizq_notifications"
    private val notificationChannelName = "رزق"
    private val notificationAccentColor = Color.parseColor("#0F172A")

    private var lastNotificationFingerprint: String = ""
    private var lastNotificationAtMillis: Long = 0L

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        ensureRizqNotificationChannel()
        setupMediaSaverChannel(flutterEngine)
        setupNotificationsChannel(flutterEngine)
    }

    private fun setupMediaSaverChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaSaverChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method != "saveMediaToGallery") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                try {
                    val bytes = call.argument<ByteArray>("bytes")
                    val fileName = call.argument<String>("fileName")
                        ?: "rizq_${System.currentTimeMillis()}"
                    val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
                    val isVideo = call.argument<Boolean>("isVideo") ?: false

                    if (bytes == null || bytes.isEmpty()) {
                        result.error("EMPTY_BYTES", "Media bytes are empty", null)
                        return@setMethodCallHandler
                    }

                    val savedUri = saveMedia(bytes, fileName, mimeType, isVideo)
                    result.success(savedUri.toString())
                } catch (e: Exception) {
                    result.error("SAVE_FAILED", e.message ?: "Save failed", null)
                }
            }
    }

    private fun setupNotificationsChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notificationsChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method != "showNotification") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                try {
                    val title = call.argument<String>("title") ?: "رزق"
                    val body = call.argument<String>("body") ?: ""
                    val badge = call.argument<Int>("badge") ?: 0

                    if (!canPostNotifications()) {
                        result.error(
                            "NOTIFICATION_PERMISSION_DENIED",
                            "Notification permission is not granted",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    showRizqNotification(title, body, badge)
                    result.success(true)
                } catch (e: Exception) {
                    result.error(
                        "NOTIFICATION_FAILED",
                        e.message ?: "Notification failed",
                        null
                    )
                }
            }
    }

    private fun canPostNotifications(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    private fun showRizqNotification(
        title: String,
        body: String,
        badge: Int
    ) {
        val notificationManager =
            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        createRizqNotificationChannel(notificationManager)

        if (shouldSuppressDuplicateNotification(title, body)) {
            return
        }

        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)

        launchIntent.addFlags(
            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        )

        val pendingIntentFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }

        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            pendingIntentFlags
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, notificationChannelId)
        } else {
            Notification.Builder(this)
        }

        val smallIconResId = resolveSmallNotificationIcon()
        val largeIconBitmap = loadRizqLargeIconBitmap()

        val notificationBuilder = builder
            .setSmallIcon(smallIconResId)
            .setLargeIcon(largeIconBitmap)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(pendingIntent)
            .setAutoCancel(true)
            .setShowWhen(true)
            .setWhen(System.currentTimeMillis())
            .setNumber(badge)
            .setColor(notificationAccentColor)
            .setPriority(Notification.PRIORITY_HIGH)
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notificationBuilder.setBadgeIconType(Notification.BADGE_ICON_LARGE)
        }

        val notification = notificationBuilder.build()

        val notificationId = (System.currentTimeMillis() % Int.MAX_VALUE).toInt()
        notificationManager.notify(notificationId, notification)
    }

    private fun resolveSmallNotificationIcon(): Int {
        val customIcon = resources.getIdentifier(
            "ic_stat_rizq",
            "drawable",
            packageName
        )

        if (customIcon != 0) {
            return customIcon
        }

        return applicationInfo.icon
    }

    private fun loadRizqLargeIconBitmap(): Bitmap? {
        return try {
            val drawable = applicationInfo.loadIcon(packageManager)
            drawableToBitmap(drawable, 96)
        } catch (_: Exception) {
            null
        }
    }

    private fun drawableToBitmap(drawable: Drawable, sizePx: Int): Bitmap {
        if (drawable is BitmapDrawable && drawable.bitmap != null) {
            val source = drawable.bitmap
            return Bitmap.createScaledBitmap(source, sizePx, sizePx, true)
        }

        val bitmap = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawable.setBounds(0, 0, canvas.width, canvas.height)
        drawable.draw(canvas)
        return bitmap
    }

    private fun ensureRizqNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

        val notificationManager =
            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        createRizqNotificationChannel(notificationManager)
    }

    private fun shouldSuppressDuplicateNotification(
        title: String,
        body: String
    ): Boolean {
        val now = System.currentTimeMillis()
        val fingerprint = "${title.trim()}::${body.trim()}"

        if (
            fingerprint == lastNotificationFingerprint &&
            now - lastNotificationAtMillis < 8000L
        ) {
            return true
        }

        lastNotificationFingerprint = fingerprint
        lastNotificationAtMillis = now
        return false
    }

    private fun createRizqNotificationChannel(
        notificationManager: NotificationManager
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

        val existingChannel = notificationManager.getNotificationChannel(notificationChannelId)
        if (existingChannel != null) return

        val channel = NotificationChannel(
            notificationChannelId,
            notificationChannelName,
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "تنبيهات الطلبات والمحفظة والدعم داخل تطبيق رزق"
            enableLights(true)
            lightColor = notificationAccentColor
            enableVibration(true)
            setShowBadge(true)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }

        notificationManager.createNotificationChannel(channel)
    }

    private fun saveMedia(
        bytes: ByteArray,
        fileName: String,
        mimeType: String,
        isVideo: Boolean
    ): Uri {
        val resolver = applicationContext.contentResolver
        val nowSeconds = System.currentTimeMillis() / 1000

        val collection = if (isVideo) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            } else {
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            }
        } else {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            } else {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            }
        }

        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.DATE_ADDED, nowSeconds)
            put(MediaStore.MediaColumns.DATE_MODIFIED, nowSeconds)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    if (isVideo) "Movies/Rizq" else "Pictures/Rizq"
                )
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
        }

        val uri = resolver.insert(collection, values)
            ?: throw IllegalStateException("Cannot create MediaStore item")

        var stream: OutputStream? = null
        try {
            stream = resolver.openOutputStream(uri)
                ?: throw IllegalStateException("Cannot open output stream")

            stream.write(bytes)
            stream.flush()
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        } finally {
            try {
                stream?.close()
            } catch (_: Exception) {
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val publishValues = ContentValues().apply {
                put(MediaStore.MediaColumns.IS_PENDING, 0)
                put(MediaStore.MediaColumns.DATE_ADDED, nowSeconds)
                put(MediaStore.MediaColumns.DATE_MODIFIED, nowSeconds)
            }
            resolver.update(uri, publishValues, null, null)
        }

        return uri
    }
}