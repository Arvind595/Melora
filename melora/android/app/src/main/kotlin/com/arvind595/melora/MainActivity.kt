package com.arvind595.melora

import android.accounts.Account
import android.accounts.AccountManager
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/** Answers the `melora/platform` channel. The Dart side is lib/platform/bridge.dart. */
class MainActivity : FlutterActivity() {
    private val background = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /** The call waiting for another screen (file picker, account picker) to finish. */
    private var waiting: MethodChannel.Result? = null
    private var toSave: ByteArray? = null

    private var channel: MethodChannel? = null

    /** What other apps handed over before the app was ready to take it. */
    private val arrived = ArrayDeque<Map<String, Any?>>()
    private var ready = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "melora/platform")
            .also { it.setMethodCallHandler(::onCall) }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // After a rotation or a restart the same intent comes again.
        if (savedInstanceState == null) receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    /** Takes what another app shares, a file opened with Melora, or a shortcut. */
    private fun receive(intent: Intent) {
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        when (intent.action) {
            Intent.ACTION_SEND, Intent.ACTION_VIEW -> {
                val link = intent.data?.takeIf { it.scheme == "https" }
                val file = if (intent.action == Intent.ACTION_VIEW) intent.data.takeIf { link == null } else sharedFile(intent)
                val said = mapOf(
                    "text" to (link?.toString() ?: intent.getStringExtra(Intent.EXTRA_TEXT)),
                    "subject" to intent.getStringExtra(Intent.EXTRA_SUBJECT),
                    "set" to if (Build.VERSION.SDK_INT >= 29) intent.getStringExtra(Intent.EXTRA_SHORTCUT_ID) else null,
                )
                if (file == null) {
                    handOver(said)
                } else {
                    background.execute {
                        val content = runCatching { readFile(file) }.getOrNull()
                        main.post { handOver(said + mapOf("file" to content, "unreadable" to (content == null))) }
                    }
                }
            }
            ACTION_DO -> handOver(mapOf("action" to intent.data?.schemeSpecificPart))
        }
    }

    private fun sharedFile(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }

    private fun handOver(incoming: Map<String, Any?>) {
        if (ready) channel?.invokeMethod("incoming", incoming) else arrived.add(incoming)
    }

    /** Name and content of a file, the way the Dart side expects it. */
    private fun readFile(uri: Uri): Map<String, Any> {
        val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }
        val stream = contentResolver.openInputStream(uri) ?: throw IOException("The file can’t be opened.")
        val bytes = stream.use { input ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                if (out.size() + read > MAX_FILE) throw IOException("The file is too large.")
                out.write(buffer, 0, read)
            }
            out.toByteArray()
        }
        return mapOf("name" to (name ?: uri.lastPathSegment ?: "file"), "bytes" to bytes)
    }

    /** Puts sets into the share sheet, so that a song can be sent right into one. */
    private fun offerSets(sets: List<Map<String, Any>>) {
        if (Build.VERSION.SDK_INT < 29) return
        val shortcuts = getSystemService(ShortcutManager::class.java) ?: return
        val most = minOf(sets.size, 4, shortcuts.maxShortcutCountPerActivity - shortcuts.manifestShortcuts.size)
        shortcuts.dynamicShortcuts = sets.take(most).mapIndexed { rank, set ->
            ShortcutInfo.Builder(this, set["id"] as String)
                .setShortLabel(set["name"] as String)
                .setIcon(setIcon((set["color"] as Number).toInt()))
                .setIntent(
                    Intent(this, MainActivity::class.java).setAction(ACTION_DO)
                        .setData(Uri.fromParts("melora", "set/${set["id"]}", null))
                )
                .setCategories(setOf("com.arvind595.melora.SET"))
                .setLongLived(true)
                .setRank(rank)
                .build()
        }
    }

    /** The crate that stands for a set everywhere in the app, in its colour. */
    private fun setIcon(color: Int): Icon {
        val size = 216
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        canvas.drawColor(0xff191720.toInt())
        paint.color = 0xfff7f3ff.toInt()
        canvas.drawRoundRect(66f, 62f, 150f, 140f, 6f, 6f, paint)
        paint.color = color
        canvas.drawRoundRect(56f, 104f, 160f, 158f, 10f, 10f, paint)
        paint.color = 0x66000000
        canvas.drawRoundRect(92f, 120f, 124f, 129f, 5f, 5f, paint)
        return Icon.createWithAdaptiveBitmap(bitmap)
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "environment" -> result.success(environment())
            "openUrl" -> result.success(
                openUrl(
                    call.argument<String>("url")!!,
                    call.argument<String>("package"),
                    call.argument<Boolean>("browser") ?: false,
                )
            )
            "saveFile" -> {
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(call.argument<String>("mime"))
                    .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                if (startFor(SAVE_FILE, intent, result)) toSave = call.argument<ByteArray>("bytes")
            }
            "openFile" -> startFor(
                OPEN_FILE,
                // File managers label lists inconsistently, so those can be any file.
                Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(call.argument<String>("mime") ?: "*/*"),
                result,
            )
            "ready" -> {
                ready = true
                while (arrived.isNotEmpty()) handOver(arrived.removeFirst())
                result.success(true)
            }
            "refreshWidgets" -> {
                Widgets.refresh(this)
                result.success(true)
            }
            "offerSets" -> {
                // Shortcuts are a convenience. Some launchers limit how often they change.
                runCatching { offerSets(call.argument("sets")!!) }
                result.success(true)
            }
            "install" -> result.success(install(File(call.argument<String>("path")!!)))
            "pickGoogleAccount" -> {
                val current = call.argument<String>("current")?.let { Account(it, GOOGLE) }
                startFor(
                    PICK_ACCOUNT,
                    AccountManager.newChooseAccountIntent(current, null, arrayOf(GOOGLE), null, null, null, null),
                    result,
                )
            }
            "share" -> {
                val send = Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                call.argument<ByteArray>("png")?.let { png ->
                    val picture = File(File(cacheDir, "shared").apply { mkdirs() }, "melora.png")
                    picture.writeBytes(png)
                    val uri = SharedFiles.uriFor(this, picture)
                    send.setType("image/png").putExtra(Intent.EXTRA_STREAM, uri)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    // Lets the share sheet show the picture.
                    send.clipData = ClipData.newRawUri(null, uri)
                }
                startActivity(Intent.createChooser(send, null))
                result.success(true)
            }
            "playSound" -> {
                val wav = call.argument<ByteArray>("bytes")!!
                background.execute { playSound(wav) }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    /** Hands a downloaded version to Android's own installer, which asks the user. */
    private fun install(apk: File): String {
        if (!packageManager.canRequestPackageInstalls()) {
            startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.fromParts("package", packageName, null))
            )
            return "permission"
        }
        val view = Intent(Intent.ACTION_VIEW)
            .setDataAndType(SharedFiles.uriFor(this, apk), "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        return if (launch(view)) "started" else "failed"
    }

    private fun environment(): Map<String, Any?> {
        val legacy = getDatabasePath("melora-collection.db")
        val old = getSharedPreferences("native-settings", MODE_PRIVATE)
        val name = Settings.Global.getString(contentResolver, "device_name")
        return mapOf(
            "data" to filesDir.path,
            "cache" to cacheDir.path,
            "architectures" to Build.SUPPORTED_ABIS.toList(),
            "device" to (name?.takeIf { it.isNotBlank() } ?: Build.MODEL),
            // Left by the earlier native version of the app.
            "legacyDatabase" to legacy.path.takeIf { legacy.isFile },
            "legacySettings" to old.all.filterValues { it is String || it is Boolean },
        )
    }

    private fun startFor(code: Int, intent: Intent, result: MethodChannel.Result): Boolean {
        if (waiting != null) {
            result.error("busy", "Another screen is already open.", null)
            return false
        }
        return try {
            waiting = result
            startActivityForResult(intent, code)
            true
        } catch (_: ActivityNotFoundException) {
            waiting = null
            result.error("unavailable", "This device has no app for that.", null)
            false
        }
    }

    @Deprecated("The plain activity result API is what FlutterActivity supports.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode !in setOf(SAVE_FILE, OPEN_FILE, PICK_ACCOUNT)) return
        val result = waiting ?: return
        val bytes = toSave
        waiting = null
        toSave = null
        val uri = data?.data
        val accepted = resultCode == Activity.RESULT_OK
        when {
            requestCode == PICK_ACCOUNT ->
                result.success(if (accepted) data?.getStringExtra(AccountManager.KEY_ACCOUNT_NAME) else null)
            !accepted || uri == null -> result.success(if (requestCode == SAVE_FILE) false else null)
            requestCode == SAVE_FILE -> inBackground(result) {
                val stream = contentResolver.openOutputStream(uri, "wt") ?: throw IOException("The file can’t be written.")
                stream.use { it.write(bytes ?: ByteArray(0)) }
                true
            }
            else -> inBackground(result) { readFile(uri) }
        }
    }

    private fun inBackground(result: MethodChannel.Result, work: () -> Any) = background.execute {
        val outcome = runCatching(work)
        main.post {
            outcome.fold(result::success) { result.error("file", it.message ?: "The file can’t be used.", null) }
        }
    }

    /** Plays 16-bit mono PCM from a WAV file with the usual 44-byte header. */
    private fun playSound(wav: ByteArray) {
        try {
            val rate = (0..3).sumOf { (wav[24 + it].toInt() and 0xff) shl (8 * it) }
            val size = wav.size - 44
            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(rate)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build()
                )
                .setTransferMode(AudioTrack.MODE_STATIC)
                .setBufferSizeInBytes(size)
                .build()
            track.write(wav, 44, size)
            track.play()
            Thread.sleep(size * 1000L / 2 / rate + 60)
            track.release()
        } catch (_: RuntimeException) {
            // Some devices refuse short sounds while their audio output is busy.
        }
    }

    override fun onDestroy() {
        background.shutdown()
        super.onDestroy()
    }

    companion object {
        const val ACTION_DO = "com.arvind595.melora.DO"
        private const val GOOGLE = "com.google"
        private const val SAVE_FILE = 8101
        private const val OPEN_FILE = 8102
        private const val PICK_ACCOUNT = 8103
        private const val MAX_FILE = 64 * 1024 * 1024
    }
}
