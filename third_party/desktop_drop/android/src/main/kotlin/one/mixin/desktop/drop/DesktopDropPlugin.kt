package one.mixin.desktop.drop

import android.app.Activity
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.util.Log
import android.view.DragEvent
import android.view.View
import android.view.ViewGroup
import androidx.annotation.NonNull
import androidx.annotation.RequiresApi
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.io.File
import java.util.UUID
import kotlin.concurrent.thread

class DesktopDropPlugin : FlutterPlugin, MethodCallHandler, ActivityAware {

    companion object {
        private const val TAG = "DesktopDropPlugin"
    }

    private var channel: MethodChannel? = null

    private var dragView: View? = null
    private var activity: Activity? = null

    // Whether Dart was told of a drag over the window that has not ended.
    private var inside = false

    private val dragListener = View.OnDragListener { _, event ->
        val channel = channel ?: return@OnDragListener false
        when (event.action) {
            DragEvent.ACTION_DRAG_ENTERED -> {
                inside = true
                channel.invokeMethod("entered", position(event))
            }
            DragEvent.ACTION_DRAG_LOCATION -> {
                channel.invokeMethod("updated", position(event))
            }
            DragEvent.ACTION_DRAG_EXITED, DragEvent.ACTION_DRAG_ENDED -> {
                // A drop ends its drag too: Dart has it from handleDrop.
                if (inside) channel.invokeMethod("exited", null)
                inside = false
            }
            DragEvent.ACTION_DROP -> {
                inside = false
                val activity = activity
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && activity != null) {
                    handleDrop(event, channel, activity)
                } else {
                    channel.invokeMethod("exited", null)
                }
            }
        }
        return@OnDragListener true
    }

    private fun position(event: DragEvent) = listOf(event.x.toDouble(), event.y.toDouble())

    // Another app lends its files only until the permission is released, and
    // gives them as content URIs: each is copied into the cache first, off the
    // main thread, and Dart gets the path of the copy.
    @RequiresApi(Build.VERSION_CODES.N)
    private fun handleDrop(event: DragEvent, channel: MethodChannel, activity: Activity) {
        val clip = event.clipData
        val uris = (0 until (clip?.itemCount ?: 0)).mapNotNull { clip.getItemAt(it)?.uri }
        // Null when nothing in the drop needs one.
        val permission = activity.requestDragAndDropPermissions(event)
        thread(name = "desktop_drop") {
            val paths = uris.map { copy(activity, it) ?: it.toString() }
            Handler(Looper.getMainLooper()).post {
                permission?.release()
                channel.invokeMethod("performOperation", paths)
            }
        }
    }

    // Null for what cannot be read as a file, a folder among them.
    private fun copy(activity: Activity, uri: Uri): String? = try {
        val resolver = activity.contentResolver
        val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
            ?: uri.lastPathSegment
        // The name comes from another app: only its last part, never a path.
        val safe = File(name ?: "").name.ifEmpty { "dropped" }
        resolver.openInputStream(uri)?.use { input ->
            val folder = File(activity.cacheDir, "drops/${UUID.randomUUID()}")
            folder.mkdirs()
            val file = File(folder, if (safe == "." || safe == "..") "dropped" else safe)
            file.outputStream().use { input.copyTo(it) }
            file.path
        }
    } catch (e: Exception) {
        Log.w(TAG, "could not read a dropped file", e)
        null
    }

    override fun onAttachedToEngine(@NonNull flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "desktop_drop")
        channel?.setMethodCallHandler(this)
    }

    override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: Result) {
        when (call.method) {
            "isBesideAnotherApp" -> result.success(
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                    activity?.isInMultiWindowMode == true
            )
            else -> result.notImplemented()
        }
    }

    override fun onDetachedFromEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        val content = binding.activity.findViewById<ViewGroup>(android.R.id.content)
        if (content == null) {
            Log.e(TAG, "onAttachedToActivity: can not find android.R.id.content")
            return
        }
        content.setOnDragListener(dragListener)
        dragView = content
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
    }

    override fun onDetachedFromActivity() {
        dragView?.setOnDragListener(null)
        activity = null
    }
}

