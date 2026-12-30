package io.github.sharon_xa.cinemakom

import android.Manifest
import android.app.ActivityManager
import android.app.UiModeManager
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.media.AudioManager
import android.media.MediaScannerConnection
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Debug
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.StatFs
import android.provider.DocumentsContract
import android.provider.Settings
import android.util.Log
import android.view.Display
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.renderer.FlutterRenderer
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.roundToInt

/**
 * The phone and tablet entry, declared portrait in the manifest. TVs launch
 * [TvActivity] (landscape, LEANBACK_LAUNCHER), which is this same activity.
 */
open class MainActivity : FlutterActivity() {
    private val isTv: Boolean by lazy { isTvDevice() }
    private val oldGraphics: Boolean by lazy { isOldGraphics(glEsVersion) }

    override fun onCreate(savedInstanceState: Bundle?) {
        CinemakomApplication.startStep(Start.ACTIVITY)
        // A TV that opens this entry anyway (`flutter run`, a launcher that
        // lists LAUNCHER apps) gets landscape. Phones keep the manifest's
        // portrait.
        if (isTv) {
            requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
        }
        // Two bad starts: Flutter stays out (docs/CRASHES.md §5.2). It asks
        // for its engine once Android's own part of onCreate is done and
        // before it loads any native code; without one it isn't attached, and
        // every later call skips it. The saved state is Flutter's.
        recovering = CinemakomApplication.recover
        try {
            super.onCreate(if (recovering) null else savedInstanceState)
        } catch (e: NoEngine) {
            CinemakomApplication.startStep(Start.RECOVERY)
            Log.i("cinemakom", "recovery screen")
            RecoveryScreen(this) {
                CinemakomApplication.recover = false
                recreate()
            }.show()
            return
        }
        requestHighestRefreshRate()
    }

    private var recovering = false

    private class NoEngine : RuntimeException()

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // Flutter takes Back only while it's attached.
        if (recovering) finish() else @Suppress("DEPRECATION") super.onBackPressed()
    }

    // TVs draw with Skia, not Impeller: on the TCL (MediaTek MT5896) Impeller
    // on Vulkan showed a 4K video frame too long every 1-2 s, Skia almost
    // never; 1080p was smooth on both (docs/TV.md §9, 2026-11-21). Flutter
    // plans to remove this opt-out: re-measure with tool/tv_cadence.sh, which
    // names the renderer, when upgrading Flutter. Phones keep Impeller.
    // Not getFlutterShellArgs: Flutter 3.50 looks that override up by name,
    // R8 renames it, and release builds drew with Impeller. An old graphics
    // chip draws with Skia too, also in a box that doesn't say it's a TV
    // (Graphics.kt).
    override fun getFlutterEngineFlags(): List<String> =
        super.getFlutterEngineFlags() +
            if (isTv || oldGraphics) listOf("--enable-impeller=false") else emptyList()

    /** Called just before Flutter makes its engine; `null` lets it. */
    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        if (recovering) throw NoEngine()
        CinemakomApplication.startStep("engine")
        return super.provideFlutterEngine(context)
    }

    /** Never the intent's: any app could send some. */
    override fun getDartEntrypointArgs(): List<String> =
        CinemakomApplication.dartArgs()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // Every plugin is made and attached in here.
        CinemakomApplication.startStep("plugins")
        // Video through a SurfaceTexture (Graphics.kt). Flutter's own switch,
        // named for debugging, but it does the same for old Huaweis; only
        // video_player asks for these textures. Never with Impeller on
        // Vulkan, which an old chip doesn't have.
        if (oldGraphics) FlutterRenderer.debugForceSurfaceProducerGlTextures = true
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PLATFORM_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isTv" -> result.success(isTv)
                "crashReportsOn" -> {
                    CrashReports.turn(on = call.argument<Boolean>("on") == true)
                    result.success(null)
                }
                "appLanguage" -> {
                    CrashReports.setLanguage(call.argument<String>("code")!!)
                    result.success(null)
                }
                "crashReport" -> {
                    CrashReports.dartError(
                        call.argument<String>("type")!!,
                        call.argument<String>("stack").orEmpty(),
                        handled = call.argument<Boolean>("handled") == true,
                        fatal = call.argument<Boolean>("fatal") == true,
                    )
                    result.success(null)
                }
                // An Android Go class device (about 2 GB or less): the tab
                // bar stays solid there, no liquid glass (DESIGN.md §5).
                "isLowRamDevice" -> result.success(
                    (getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager)
                        .isLowRamDevice,
                )
                // Free bytes where downloads go (docs/TV.md §7.4). The folder
                // may not exist yet (Movies/Cinemakom before the first
                // download): ask its nearest existing parent, same volume.
                "freeBytes" -> result.success(
                    try {
                        var dir: File? = File(call.argument<String>("path")!!)
                        while (dir != null && !dir.exists()) dir = dir.parentFile
                        dir?.let { StatFs(it.path).availableBytes }
                    } catch (e: Exception) {
                        null
                    },
                )
                // Whether the system lets the app work behind (ColorOS's "Allow
                // background activity" puts it on this list), and the page
                // where the user allows it (docs/DOWNLOADS.md §13.44).
                "backgroundAllowed" -> result.success(
                    (getSystemService(Context.POWER_SERVICE) as PowerManager)
                        .isIgnoringBatteryOptimizations(packageName),
                )
                "openAppInfo" -> result.success(
                    try {
                        startActivity(
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.fromParts("package", packageName, null),
                                // Its own task: on top of ours, opening the
                                // app again would show the settings page.
                                // Cleared, or Android brings back a page left
                                // open there, with old values.
                            ).addFlags(
                                Intent.FLAG_ACTIVITY_NEW_TASK or
                                    Intent.FLAG_ACTIVITY_CLEAR_TASK,
                            ),
                        )
                        true
                    } catch (e: Exception) {
                        false
                    },
                )
                "openVideo" -> result.success(
                    openVideo(
                        call.argument<String>("path")!!,
                        call.argument<String>("title"),
                        call.argument<List<String>>("subtitles").orEmpty(),
                        call.argument<List<String>>("names").orEmpty(),
                        call.argument<Boolean>("showSubtitles") ?: true,
                    ),
                )
                // The player's swipe on the right half, without Android's slider
                "mediaVolume" -> result.success(
                    audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() /
                        audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC),
                )
                "setMediaVolume" -> {
                    val level = call.argument<Double>("level")!!.coerceIn(0.0, 1.0)
                    val most = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                    try {
                        audio.setStreamVolume(
                            AudioManager.STREAM_MUSIC,
                            (level * most).roundToInt(),
                            0,
                        )
                        result.success(null)
                    } catch (e: SecurityException) {
                        // Do Not Disturb can refuse it.
                        result.error("refused", null, null)
                    }
                }
                "shareTextFile" -> try {
                    shareTextFile(
                        File(call.argument<String>("path")!!),
                        call.argument<String>("subject")!!,
                    )
                    result.success(null)
                } catch (e: Exception) {
                    result.error("share", e.javaClass.simpleName, null)
                }
                // For the activity log's header and bug reports.
                "deviceName" -> result.success(
                    "${Build.MANUFACTURER} ${Build.MODEL} · Android " +
                        "${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT}) · " +
                        glEsName(glEsVersion),
                )
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                // The app's memory as `dumpsys meminfo` sums it (Java heap,
                // native, graphics…), in kB, for the memory test
                // (docs/MEMORY.md §4.1).
                "memoryStats" -> result.success(
                    Debug.MemoryInfo().also { Debug.getMemoryInfo(it) }.memoryStats,
                )
                // Once after the player closed, for ExoPlayer's buffer
                // (docs/MEMORY.md M2, fix 2), and in the memory test. On a
                // thread of its own: a collection can take tens of
                // milliseconds, and the main thread runs the platform views.
                "collectGarbage" -> Thread({
                    Runtime.getRuntime().gc()
                    runOnUiThread { result.success(null) }
                }, "cinemakom-gc").start()
                "publicMoviesDir" -> result.success(
                    try {
                        @Suppress("DEPRECATION")
                        val movies = Environment.getExternalStoragePublicDirectory(
                            Environment.DIRECTORY_MOVIES,
                        )
                        File(movies, "Cinemakom").absolutePath
                    } catch (e: Exception) {
                        null
                    },
                )
                "hasLegacyStoragePermission" -> result.success(
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ||
                        ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.WRITE_EXTERNAL_STORAGE,
                        ) == PackageManager.PERMISSION_GRANTED,
                )
                "scanFile" -> {
                    val path = call.argument<String>("path")
                    if (path != null) {
                        MediaScannerConnection.scanFile(
                            applicationContext,
                            arrayOf(path),
                            null,
                            null,
                        )
                    }
                    result.success(null)
                }
                // Settings → Downloads → Gallery and video apps
                // (docs/DOWNLOADS.md §5.6a). Off the main thread: it walks
                // the folder and talks to the documents provider.
                "noMediaAccess" -> {
                    val dir = File(call.argument<String>("path")!!)
                    background(result) { noMedia.access(dir) }
                }
                "setNoMedia" -> {
                    val dir = File(call.argument<String>("path")!!)
                    val hidden = call.argument<Boolean>("hidden")!!
                    val ask = call.argument<Boolean>("ask") ?: false
                    background(result) {
                        val answer = noMedia.set(dir, hidden)
                        if (answer == NoMedia.NEEDS_ACCESS && ask) {
                            runOnUiThread {
                                askForFolder(dir, result) { noMedia.set(dir, hidden) }
                            }
                            null
                        } else {
                            answer
                        }
                    }
                }
                // Downloads from before a reinstall (docs/DOWNLOADS.md §5.6b)
                "fileAccess" -> {
                    val file = File(call.argument<String>("path")!!)
                    background(result) { noMedia.fileAccess(file) }
                }
                "askForFolder" -> askForFolder(
                    File(call.argument<String>("path")!!),
                    result,
                ) { NoMedia.CHANGED }
                "deleteFile" -> {
                    val file = File(call.argument<String>("path")!!)
                    background(result) {
                        if (noMedia.delete(file)) NoMedia.CHANGED else NoMedia.DENIED
                    }
                }
                "readDocument" -> {
                    val uri = Uri.parse(call.argument<String>("uri")!!)
                    Thread({
                        val bytes = try {
                            contentResolver.openInputStream(uri)?.use { it.readBytes() }
                        } catch (e: Exception) {
                            null
                        }
                        runOnUiThread { result.success(bytes) }
                    }, "cinemakom-document").start()
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CONNECTIVITY_CHANNEL,
        ).setStreamHandler(ConnectivityStreamHandler(applicationContext))
    }

    private val audio by lazy { getSystemService(AUDIO_SERVICE) as AudioManager }

    /** The download engine's: it covers the app's folders and the public Movies. */
    private val fileProvider get() = "$packageName.com.bbflight.background_downloader.fileprovider"

    private fun shareTextFile(file: File, subject: String) {
        val send = Intent(Intent.ACTION_SEND)
            .setType("text/plain")
            .putExtra(Intent.EXTRA_STREAM, FileProvider.getUriForFile(this, fileProvider, file))
            .putExtra(Intent.EXTRA_SUBJECT, subject)
            .putExtra(Intent.EXTRA_TITLE, subject)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        startActivity(Intent.createChooser(send, subject))
    }

    /**
     * Opens a finished download in another app, with its subtitles
     * (docs/DOWNLOADS.md §13.45). Android has no standard for subtitles, only
     * the extras players read: `subs`, as a list (Next Player reads no array),
     * with each file twice, as our provider's link (Next Player can't open the
     * file) and as the file (MX Player skips the link), and VLC's
     * `subtitles_location`, a path.
     */
    private fun openVideo(
        path: String,
        title: String?,
        subtitles: List<String>,
        names: List<String>,
        showSubtitles: Boolean,
    ): Boolean = try {
        fun uriOf(file: String): Uri = when (val access = noMedia.fileAccess(File(file))) {
            NoMedia.DIRECT, NoMedia.DENIED ->
                FileProvider.getUriForFile(this, fileProvider, File(file))
            else -> Uri.parse(access)
        }
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uriOf(path), "video/mp4")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (title != null) intent.putExtra("title", title)
        val subs = subtitles.map { uriOf(it) }
        if (subs.isNotEmpty()) {
            val files = subtitles.map { Uri.fromFile(File(it)) }
            intent.putParcelableArrayListExtra("subs", ArrayList(subs + files))
            intent.putExtra("subs.name", (names + names).toTypedArray())
            if (showSubtitles) {
                // Next Player reads the first only
                intent.putParcelableArrayListExtra(
                    "subs.enable",
                    arrayListOf(subs.first(), files.first()),
                )
                intent.putExtra("subtitles_location", subtitles.first())
            }
            // The read grant covers the data and the clip, never the extras
            intent.clipData = ClipData.newRawUri(null, subs.first()).apply {
                subs.drop(1).forEach { addItem(ClipData.Item(it)) }
            }
        }
        startActivity(intent)
        true
    } catch (e: Exception) {
        false
    }

    private val noMedia by lazy { NoMedia(applicationContext) }

    /** The folder grant being asked for, answered in [onActivityResult]. */
    private var pendingFolder: Triple<File, MethodChannel.Result, () -> String>? =
        null

    /**
     * Runs [work] on a thread of its own and answers [result] with what it
     * returns; `null` means [work] answers later itself.
     */
    private fun background(result: MethodChannel.Result, work: () -> String?) {
        Thread({
            val answer = try {
                work()
            } catch (e: Exception) {
                "failed: ${e.javaClass.simpleName}"
            }
            if (answer != null) runOnUiThread { result.success(answer) }
        }, "cinemakom-nomedia").start()
    }

    /**
     * Android's folder screen, opened at [dir], so the user can let the app
     * write `.nomedia` there and open downloads from before a reinstall
     * (scoped storage refuses both otherwise). [then] runs once it's allowed.
     */
    private fun askForFolder(
        dir: File,
        result: MethodChannel.Result,
        then: () -> String,
    ) {
        pendingFolder?.second?.success(NoMedia.CANCELLED)
        pendingFolder = Triple(dir, result, then)
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            noMedia.documentUri(dir)?.let {
                intent.putExtra(DocumentsContract.EXTRA_INITIAL_URI, it)
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, FOLDER_REQUEST)
        } catch (e: Exception) {
            pendingFolder = null
            result.success("failed: ${e.javaClass.simpleName}")
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != FOLDER_REQUEST) return
        val (dir, result, then) = pendingFolder ?: return
        pendingFolder = null
        val tree = data?.data
        if (resultCode != RESULT_OK || tree == null) {
            result.success(NoMedia.CANCELLED)
            return
        }
        background(result) {
            if (!noMedia.isTreeOf(tree, dir)) return@background NoMedia.WRONG_FOLDER
            contentResolver.takePersistableUriPermission(
                tree,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
            then()
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // The resolution can change without a restart (configChanges), and
        // the preferred mode must have the current one.
        requestHighestRefreshRate()
    }

    /**
     * Asks for the display's fastest mode at the current resolution.
     *
     * Some vendors (OnePlus/OPPO ColorOS among them) run every app that isn't
     * on their allowlist at 60 Hz, even on a 120 Hz panel with the system set
     * to 120 Hz. Flutter draws at whatever rate the display runs, so the app
     * looked half as smooth as the rest of the phone. This is a preference,
     * not a lock: battery saver, thermal limits and the user's own refresh
     * setting still win, and it only applies while this window is in front.
     *
     * Not on TVs: there a display mode is an HDMI output mode, and switching
     * it blanks the screen or leaves 4K60 (docs/TV.md §3).
     */
    private fun requestHighestRefreshRate() {
        if (isTv) return
        @Suppress("DEPRECATION")
        val display: Display = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else null)
            ?: windowManager.defaultDisplay
        val current = display.mode
        val best = display.supportedModes
            .filter {
                it.physicalWidth == current.physicalWidth &&
                    it.physicalHeight == current.physicalHeight
            }
            .maxByOrNull { it.refreshRate } ?: return
        val attributes = window.attributes
        if (attributes.preferredDisplayModeId == best.modeId) return
        attributes.preferredDisplayModeId = best.modeId
        window.attributes = attributes
    }

    companion object {
        private const val PLATFORM_CHANNEL = "io.github.sharon_xa.cinemakom/platform"
        private const val CONNECTIVITY_CHANNEL = "io.github.sharon_xa.cinemakom/connectivity"
        private const val FOLDER_REQUEST = 4207
    }
}

/**
 * Emits `online`: whether the default network offers internet (docs/DOWNLOADS.md
 * §5.5: pause downloads while offline so their resume data is kept, and resume
 * when the network returns), and `network`: its handle, so going from Wi-Fi to
 * mobile data shows though both are online (docs/OFFLINE.md §4.3).
 *
 * Internet, not *validated* internet: validation is Google's connectivity
 * probe, which fails on networks that reach the Cinemana CDN fine (local ISP
 * routing without international access, VPNs). A wrong "offline" would pause
 * every download for nothing; a wrong "online" only lets the engine retry.
 *
 * Callbacks arrive on a binder thread: everything is handled on the main
 * thread, and each change is debounced so a network switch (Wi-Fi to mobile)
 * or `onLost` reading the network it just lost doesn't flap.
 */
private class ConnectivityStreamHandler(
    private val context: Context,
) : EventChannel.StreamHandler {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var sink: EventChannel.EventSink? = null
    private var lastOnline: Boolean? = null
    private var lastNetwork: Long? = null
    private val check = Runnable { checkNow() }

    /**
     * The default network as its callbacks last gave it (docs/DOWNLOADS.md
     * §13.26). `activeNetwork` is null while the system blocks this app's
     * network (Android's background restrictions, ColorOS's freezer closing
     * its sockets), so it read as "no network" and paused every download
     * whenever the app left the screen. The callbacks still give the network
     * then (`onBlockedStatusChanged`): the device is online.
     */
    @Volatile private var defaultNetwork: Network? = null
    @Volatile private var defaultCaps: NetworkCapabilities? = null
    @Volatile private var heard = false

    private fun checkNow() {
        val events = sink ?: return
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return
        val current = try {
            if (heard) defaultNetwork else cm.activeNetwork
        } catch (_: Exception) {
            null
        }
        val online = try {
            val caps = if (heard) defaultCaps else cm.getNetworkCapabilities(current)
            caps != null && caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        } catch (_: Exception) {
            true
        }
        val handle = if (online) current?.networkHandle else null
        if (online == lastOnline && handle == lastNetwork) return
        lastOnline = online
        lastNetwork = handle
        events.success(mapOf("online" to online, "network" to handle))
    }

    /** Checks again once things settle (main thread, debounced). */
    private fun schedule() {
        mainHandler.removeCallbacks(check)
        mainHandler.postDelayed(check, DEBOUNCE_MS)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return
        sink = events
        checkNow()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (defaultNetwork != network) defaultCaps = cm.getNetworkCapabilities(network)
                defaultNetwork = network
                heard = true
                schedule()
            }
            override fun onLost(network: Network) {
                if (defaultNetwork == null || defaultNetwork == network) {
                    defaultNetwork = null
                    defaultCaps = null
                }
                heard = true
                schedule()
            }
            override fun onCapabilitiesChanged(
                network: Network,
                networkCapabilities: NetworkCapabilities,
            ) {
                defaultNetwork = network
                defaultCaps = networkCapabilities
                heard = true
                schedule()
            }
            // Blocked or not, the network is there: nothing changes
            override fun onBlockedStatusChanged(network: Network, blocked: Boolean) = schedule()
            override fun onUnavailable() = schedule()
        }
        callback = cb
        try {
            cm.registerDefaultNetworkCallback(cb)
        } catch (_: Exception) {
            // Permission or OS quirk; the first answer stays.
        }
    }

    override fun onCancel(arguments: Any?) {
        mainHandler.removeCallbacks(check)
        sink = null
        lastOnline = null
        lastNetwork = null
        heard = false
        defaultNetwork = null
        defaultCaps = null
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val cb = callback
        callback = null
        if (cm != null && cb != null) {
            try {
                cm.unregisterNetworkCallback(cb)
            } catch (_: Exception) {
                // Already unregistered.
            }
        }
    }

    companion object {
        private const val DEBOUNCE_MS = 1500L
    }
}

fun Context.isTvDevice(): Boolean {
    val uiMode = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
    if (uiMode?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) {
        return true
    }
    return packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
}
