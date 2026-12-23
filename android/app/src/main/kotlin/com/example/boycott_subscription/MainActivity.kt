package com.example.boycott_subscription

import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.Executors

/**
 * Main Android activity extending [AudioServiceActivity] so `audio_service`
 * shares the primary FlutterEngine while allowing custom MethodChannels such
 * as scoped-storage public Music export (`boycott_sub/public_media_export`).
 */
class MainActivity : AudioServiceActivity() {
    companion object {
        private const val EXPORT_CHANNEL = "boycott_sub/public_media_export"
        private const val DEFAULT_FOLDER = "Boycott Sub"
        private const val REQUEST_CODE_SAF_EXPORT_TREE = 41313
    }

    private data class PendingSafExport(
        val result: MethodChannel.Result,
        val sourceAudioPath: String?,
        val audioFilename: String?,
        val audioMimeType: String?,
        val sourceLyricsPath: String?,
        val lyricsFilename: String?,
        val lyricsOnly: Boolean,
    )

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var pendingSafExport: PendingSafExport? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, EXPORT_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "exportTrack" -> handleExportTrack(call, result)
                    "exportTrackToPickedFolder" -> handleStartSafExport(call, result, lyricsOnly = false)
                    "exportLyricsToPickedFolder" -> handleStartSafExport(call, result, lyricsOnly = true)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        val pending = pendingSafExport
        pendingSafExport = null
        if (pending != null) {
            pending.result.success(hashMapOf<String, Any?>("cancelled" to true))
        }
        ioExecutor.shutdown()
        super.onDestroy()
    }

    @Suppress("DEPRECATION")
    private fun handleStartSafExport(
        call: MethodCall,
        result: MethodChannel.Result,
        lyricsOnly: Boolean,
    ) {
        if (pendingSafExport != null) {
            result.error("EXPORT_BUSY", "Another export folder picker is already open.", null)
            return
        }

        val sourceAudioPath = call.argument<String>("sourceAudioPath")?.trim().orEmpty()
        val audioFilename = call.argument<String>("audioFilename")?.trim().orEmpty()
        val audioMimeType = call.argument<String>("audioMimeType")?.trim().takeUnless { it.isNullOrEmpty() } ?: "audio/mp4"
        val sourceLyricsPath = call.argument<String>("sourceLyricsPath")?.trim()
        val lyricsFilename = call.argument<String>("lyricsFilename")?.trim()

        if (lyricsOnly) {
            if (sourceLyricsPath.isNullOrEmpty() || lyricsFilename.isNullOrEmpty()) {
                result.error("LYRICS_NOT_FOUND", "No synced .lrc lyrics are available for this track.", null)
                return
            }
            val lyricsFile = File(sourceLyricsPath)
            if (!lyricsFile.exists() || !lyricsFile.isFile || lyricsFile.length() <= 0L) {
                result.error("LYRICS_NOT_FOUND", "No synced .lrc lyrics file was found for this track.", null)
                return
            }
        } else {
            if (sourceAudioPath.isEmpty() || audioFilename.isEmpty()) {
                result.error("INVALID_ARGUMENTS", "Missing source audio path or filename.", null)
                return
            }
            val sourceAudioFile = File(sourceAudioPath)
            if (!sourceAudioFile.exists() || !sourceAudioFile.isFile) {
                result.error("SOURCE_NOT_FOUND", "Offline audio file was not found.", null)
                return
            }
        }

        pendingSafExport = PendingSafExport(
            result = result,
            sourceAudioPath = if (lyricsOnly) null else sourceAudioPath,
            audioFilename = if (lyricsOnly) null else audioFilename,
            audioMimeType = if (lyricsOnly) null else audioMimeType,
            sourceLyricsPath = sourceLyricsPath,
            lyricsFilename = lyricsFilename,
            lyricsOnly = lyricsOnly,
        )

        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            }
            startActivityForResult(intent, REQUEST_CODE_SAF_EXPORT_TREE)
        } catch (e: Exception) {
            pendingSafExport = null
            result.error(
                "EXPORT_FAILED",
                e.message ?: "Unable to open Android folder picker.",
                null,
            )
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST_CODE_SAF_EXPORT_TREE) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }

        val pending = pendingSafExport ?: return
        pendingSafExport = null

        val treeUri = data?.data
        if (resultCode != Activity.RESULT_OK || data == null || treeUri == null) {
            pending.result.success(hashMapOf<String, Any?>("cancelled" to true))
            return
        }

        val persistFlags = (data.flags) and (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        if (persistFlags != 0) {
            try {
                contentResolver.takePersistableUriPermission(treeUri, persistFlags)
            } catch (_: Exception) {
                // Some document providers allow temporary write access without persistable grants.
            }
        }

        ioExecutor.execute {
            executeSafExport(pending, treeUri)
        }
    }

    private fun executeSafExport(pending: PendingSafExport, treeUri: Uri) {
        val result = pending.result
        try {
            val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
            val parentDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)
            val folderLabel = formatTreeFolderLabel(treeUri)

            if (pending.lyricsOnly) {
                val lyricsPath = pending.sourceLyricsPath
                val lyricsName = pending.lyricsFilename
                if (lyricsPath.isNullOrEmpty() || lyricsName.isNullOrEmpty()) {
                    runOnUiThread {
                        result.error("LYRICS_NOT_FOUND", "No synced .lrc lyrics are available.", null)
                    }
                    return
                }
                val lyricsFile = File(lyricsPath)
                if (!lyricsFile.exists() || !lyricsFile.isFile || lyricsFile.length() <= 0L) {
                    runOnUiThread {
                        result.error("LYRICS_NOT_FOUND", "No synced .lrc lyrics file was found.", null)
                    }
                    return
                }
                val lyricsWrite = writeFileToSafTree(
                    treeUri = treeUri,
                    treeDocId = treeDocId,
                    parentDocUri = parentDocUri,
                    sourceFile = lyricsFile,
                    filename = lyricsName,
                    mimeType = "application/octet-stream",
                )
                val payload = hashMapOf<String, Any?>(
                    "cancelled" to false,
                    "alreadyExported" to lyricsWrite.alreadyExisted,
                    "lyricsExported" to true,
                    "lyricsUri" to lyricsWrite.uri.toString(),
                    "lyricsFilename" to lyricsWrite.filename,
                    "lyricsRelativePath" to folderLabel,
                )
                runOnUiThread { result.success(payload) }
                return
            }

            val audioPath = pending.sourceAudioPath
            val audioName = pending.audioFilename
            val audioMime = pending.audioMimeType?.trim().takeUnless { it.isNullOrEmpty() } ?: "audio/mp4"
            if (audioPath.isNullOrEmpty() || audioName.isNullOrEmpty()) {
                runOnUiThread {
                    result.error("INVALID_ARGUMENTS", "Missing source audio path or filename.", null)
                }
                return
            }
            val audioFile = File(audioPath)
            if (!audioFile.exists() || !audioFile.isFile) {
                runOnUiThread {
                    result.error("SOURCE_NOT_FOUND", "Offline audio file was not found.", null)
                }
                return
            }

            val audioWrite = writeFileToSafTree(
                treeUri = treeUri,
                treeDocId = treeDocId,
                parentDocUri = parentDocUri,
                sourceFile = audioFile,
                filename = audioName,
                mimeType = audioMime,
            )

            var lyricsExported = false
            var savedLyricsUri: String? = null
            var savedLyricsFilename: String? = null
            var savedLyricsRelativePath: String? = null
            var lyricsWarning: String? = null

            val lyricsPath = pending.sourceLyricsPath
            val lyricsName = pending.lyricsFilename
            if (!lyricsPath.isNullOrEmpty() && !lyricsName.isNullOrEmpty()) {
                val lyricsFile = File(lyricsPath)
                if (lyricsFile.exists() && lyricsFile.isFile && lyricsFile.length() > 0L) {
                    try {
                        val lyricsWrite = writeFileToSafTree(
                            treeUri = treeUri,
                            treeDocId = treeDocId,
                            parentDocUri = parentDocUri,
                            sourceFile = lyricsFile,
                            filename = lyricsName,
                            mimeType = "application/octet-stream",
                        )
                        lyricsExported = true
                        savedLyricsUri = lyricsWrite.uri.toString()
                        savedLyricsFilename = lyricsWrite.filename
                        savedLyricsRelativePath = folderLabel
                    } catch (e: Exception) {
                        lyricsWarning = e.message ?: "Audio saved, but the .lrc lyrics file could not be written to this folder."
                    }
                }
            }

            val payload = hashMapOf<String, Any?>(
                "cancelled" to false,
                "audioUri" to audioWrite.uri.toString(),
                "audioFilename" to audioWrite.filename,
                "audioRelativePath" to folderLabel,
                "alreadyExported" to audioWrite.alreadyExisted,
                "lyricsExported" to lyricsExported,
                "lyricsUri" to savedLyricsUri,
                "lyricsFilename" to savedLyricsFilename,
                "lyricsRelativePath" to savedLyricsRelativePath,
                "lyricsWarning" to lyricsWarning,
            )
            runOnUiThread { result.success(payload) }
        } catch (e: SecurityException) {
            runOnUiThread {
                result.error(
                    "PERMISSION_DENIED",
                    e.message ?: "Permission denied for the selected folder.",
                    null,
                )
            }
        } catch (e: IOException) {
            val msg = e.message ?: "I/O error while saving to the selected folder."
            val code = if (isOutOfSpace(e)) "INSUFFICIENT_STORAGE" else "EXPORT_IO_ERROR"
            runOnUiThread { result.error(code, msg, null) }
        } catch (e: Exception) {
            runOnUiThread {
                result.error(
                    "EXPORT_FAILED",
                    e.message ?: "Unexpected error while saving to the selected folder.",
                    null,
                )
            }
        }
    }

    private data class SafWriteOutcome(
        val uri: Uri,
        val filename: String,
        val alreadyExisted: Boolean,
    )

    private fun writeFileToSafTree(
        treeUri: Uri,
        treeDocId: String,
        parentDocUri: Uri,
        sourceFile: File,
        filename: String,
        mimeType: String,
    ): SafWriteOutcome {
        val existingUri = findExistingSafChildUri(treeUri, treeDocId, filename)
        if (existingUri != null) {
            return SafWriteOutcome(
                uri = existingUri,
                filename = filename,
                alreadyExisted = true,
            )
        }

        val targetUri = DocumentsContract.createDocument(
            contentResolver,
            parentDocUri,
            mimeType,
            filename,
        ) ?: throw IOException("Selected folder declined creating $filename.")

        try {
            contentResolver.openOutputStream(targetUri, "wt")?.use { output ->
                FileInputStream(sourceFile).use { input ->
                    input.copyTo(output, bufferSize = 64 * 1024)
                }
                output.flush()
            } ?: throw IOException("Unable to open output stream for $filename.")

            return SafWriteOutcome(
                uri = targetUri,
                filename = filename,
                alreadyExisted = false,
            )
        } catch (e: Exception) {
            try {
                DocumentsContract.deleteDocument(contentResolver, targetUri)
            } catch (_: Exception) {
            }
            throw e
        }
    }

    private fun findExistingSafChildUri(
        treeUri: Uri,
        treeDocId: String,
        displayName: String,
    ): Uri? {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, treeDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
        )
        return try {
            contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
                val idIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                if (idIdx < 0 || nameIdx < 0) {
                    return null
                }
                while (cursor.moveToNext()) {
                    val existingName = cursor.getString(nameIdx)
                    if (existingName != null && existingName == displayName) {
                        val docId = cursor.getString(idIdx)
                        if (!docId.isNullOrEmpty()) {
                            return DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                        }
                    }
                }
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun formatTreeFolderLabel(treeUri: Uri): String {
        val rawDocId = try {
            DocumentsContract.getTreeDocumentId(treeUri)
        } catch (_: Exception) {
            null
        }
        val cleaned = rawDocId?.trim().takeUnless { it.isNullOrEmpty() } ?: return "selected folder"
        val colonIndex = cleaned.indexOf(':')
        if (colonIndex >= 0 && colonIndex < cleaned.length - 1) {
            val relative = cleaned.substring(colonIndex + 1).trim().trim('/')
            if (relative.isNotEmpty()) {
                return relative
            }
        }
        return cleaned.trim('/').takeUnless { it.isEmpty() } ?: "selected folder"
    }

    private fun handleExportTrack(call: MethodCall, result: MethodChannel.Result) {
        val sourceAudioPath = call.argument<String>("sourceAudioPath")?.trim().orEmpty()
        val audioFilename = call.argument<String>("audioFilename")?.trim().orEmpty()
        val audioMimeType = call.argument<String>("audioMimeType")?.trim().takeUnless { it.isNullOrEmpty() } ?: "audio/mp4"
        val title = call.argument<String>("title")?.trim().orEmpty()
        val artist = call.argument<String>("artist")?.trim().orEmpty()
        val album = call.argument<String>("album")?.trim().orEmpty()
        val folderName = call.argument<String>("folderName")?.trim().takeUnless { it.isNullOrEmpty() } ?: DEFAULT_FOLDER
        val relativePath = call.argument<String>("relativePath")?.trim().takeUnless { it.isNullOrEmpty() } ?: "Music/$folderName"
        val existingAudioUri = call.argument<String>("existingAudioUri")?.trim()
        val sourceLyricsPath = call.argument<String>("sourceLyricsPath")?.trim()
        val lyricsFilename = call.argument<String>("lyricsFilename")?.trim()
        val existingLyricsUri = call.argument<String>("existingLyricsUri")?.trim()
        val existingLyricsRelativePath = call.argument<String>("existingLyricsRelativePath")?.trim()

        if (sourceAudioPath.isEmpty() || audioFilename.isEmpty()) {
            result.error("INVALID_ARGUMENTS", "Missing source audio path or filename.", null)
            return
        }

        val sourceAudioFile = File(sourceAudioPath)
        if (!sourceAudioFile.exists() || !sourceAudioFile.isFile) {
            result.error("SOURCE_NOT_FOUND", "Offline audio file was not found.", null)
            return
        }

        ioExecutor.execute {
            try {
                val audioResult = exportAudioFile(
                    sourceFile = sourceAudioFile,
                    filename = audioFilename,
                    mimeType = audioMimeType,
                    title = title,
                    artist = artist,
                    album = album,
                    folderName = folderName,
                    relativePath = relativePath,
                    existingUriString = existingAudioUri,
                )

                var lyricsExported = false
                var savedLyricsUri: String? = null
                var savedLyricsFilename: String? = null
                var savedLyricsRelativePath: String? = null
                var lyricsWarning: String? = null

                if (!sourceLyricsPath.isNullOrEmpty() && !lyricsFilename.isNullOrEmpty()) {
                    val lyricsFile = File(sourceLyricsPath)
                    if (lyricsFile.exists() && lyricsFile.length() > 0L) {
                        val lyricsOutcome = exportLyricsSidecar(
                            sourceFile = lyricsFile,
                            filename = lyricsFilename,
                            folderName = folderName,
                            musicRelativePath = relativePath,
                            existingUriString = existingLyricsUri,
                            existingRelativePath = existingLyricsRelativePath,
                        )
                        lyricsExported = lyricsOutcome.exported
                        savedLyricsUri = lyricsOutcome.uri
                        savedLyricsFilename = lyricsOutcome.filename
                        savedLyricsRelativePath = lyricsOutcome.relativePath
                        lyricsWarning = lyricsOutcome.warning
                    }
                }

                val payload = hashMapOf<String, Any?>(
                    "audioUri" to audioResult.uri,
                    "audioFilename" to audioResult.filename,
                    "audioRelativePath" to audioResult.relativePath,
                    "alreadyExported" to audioResult.alreadyExisted,
                    "lyricsExported" to lyricsExported,
                    "lyricsUri" to savedLyricsUri,
                    "lyricsFilename" to savedLyricsFilename,
                    "lyricsRelativePath" to savedLyricsRelativePath,
                    "lyricsWarning" to lyricsWarning,
                )
                runOnUiThread { result.success(payload) }
            } catch (e: SecurityException) {
                runOnUiThread {
                    result.error(
                        "PERMISSION_DENIED",
                        e.message ?: "Storage permission denied during export.",
                        null,
                    )
                }
            } catch (e: IOException) {
                val msg = e.message ?: "I/O error while exporting audio file."
                val code = if (isOutOfSpace(e)) "INSUFFICIENT_STORAGE" else "EXPORT_IO_ERROR"
                runOnUiThread { result.error(code, msg, null) }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error(
                        "EXPORT_FAILED",
                        e.message ?: "Unexpected Android export error.",
                        null,
                    )
                }
            }
        }
    }

    private data class AudioExportOutcome(
        val uri: String,
        val filename: String,
        val relativePath: String,
        val alreadyExisted: Boolean,
    )

    private data class LyricsExportOutcome(
        val exported: Boolean,
        val uri: String? = null,
        val filename: String? = null,
        val relativePath: String? = null,
        val warning: String? = null,
    )

    private fun exportAudioFile(
        sourceFile: File,
        filename: String,
        mimeType: String,
        title: String,
        artist: String,
        album: String,
        folderName: String,
        relativePath: String,
        existingUriString: String?,
    ): AudioExportOutcome {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val normalizedRel = ensureTrailingSlash(relativePath)

            // 1. Check previously saved MediaStore URI.
            if (!existingUriString.isNullOrEmpty() && existingUriString.startsWith("content://")) {
                val existingUri = Uri.parse(existingUriString)
                if (contentUriExists(existingUri)) {
                    return AudioExportOutcome(
                        uri = existingUriString,
                        filename = filename,
                        relativePath = relativePath,
                        alreadyExisted = true,
                    )
                }
            }

            // 2. Query MediaStore by DISPLAY_NAME + RELATIVE_PATH to avoid `(1)` duplicates.
            findExistingMediaUri(
                collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
                displayName = filename,
                relativePath = normalizedRel,
            )?.let { foundUri ->
                return AudioExportOutcome(
                    uri = foundUri.toString(),
                    filename = filename,
                    relativePath = relativePath,
                    alreadyExisted = true,
                )
            }

            // 3. Insert new pending audio record under Music/Boycott Sub/.
            val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.DISPLAY_NAME, filename)
                put(MediaStore.Audio.Media.MIME_TYPE, mimeType)
                put(MediaStore.Audio.Media.RELATIVE_PATH, normalizedRel)
                put(MediaStore.Audio.Media.IS_MUSIC, 1)
                put(MediaStore.Audio.Media.IS_PENDING, 1)
                if (title.isNotEmpty()) put(MediaStore.Audio.Media.TITLE, title)
                if (artist.isNotEmpty()) put(MediaStore.Audio.Media.ARTIST, artist)
                if (album.isNotEmpty()) put(MediaStore.Audio.Media.ALBUM, album)
            }

            val targetUri = contentResolver.insert(collection, values)
                ?: throw IOException("MediaStore declined creating $filename in $relativePath.")

            try {
                contentResolver.openOutputStream(targetUri, "w")?.use { output ->
                    FileInputStream(sourceFile).use { input ->
                        input.copyTo(output, bufferSize = 64 * 1024)
                    }
                    output.flush()
                } ?: throw IOException("Unable to open MediaStore output stream for $filename.")

                val publishValues = ContentValues().apply {
                    put(MediaStore.Audio.Media.IS_PENDING, 0)
                }
                contentResolver.update(targetUri, publishValues, null, null)

                return AudioExportOutcome(
                    uri = targetUri.toString(),
                    filename = filename,
                    relativePath = relativePath,
                    alreadyExisted = false,
                )
            } catch (e: Exception) {
                try {
                    contentResolver.delete(targetUri, null, null)
                } catch (_: Exception) {
                }
                throw e
            }
        } else {
            // Legacy fallback for API < 29 (app-scoped external Music directory or public Music dir).
            @Suppress("DEPRECATION")
            val baseMusic = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)
            val dir = File(baseMusic, folderName)
            if (!dir.exists() && !dir.mkdirs()) {
                throw IOException("Unable to create Music/$folderName directory.")
            }
            val dest = File(dir, filename)
            if (dest.exists() && dest.length() == sourceFile.length()) {
                return AudioExportOutcome(
                    uri = Uri.fromFile(dest).toString(),
                    filename = filename,
                    relativePath = relativePath,
                    alreadyExisted = true,
                )
            }
            FileInputStream(sourceFile).use { input ->
                FileOutputStream(dest).use { output ->
                    input.copyTo(output, bufferSize = 64 * 1024)
                    output.flush()
                }
            }
            MediaScannerConnection.scanFile(
                applicationContext,
                arrayOf(dest.absolutePath),
                arrayOf(mimeType),
                null,
            )
            return AudioExportOutcome(
                uri = Uri.fromFile(dest).toString(),
                filename = filename,
                relativePath = relativePath,
                alreadyExisted = false,
            )
        }
    }

    private fun exportLyricsSidecar(
        sourceFile: File,
        filename: String,
        folderName: String,
        musicRelativePath: String,
        existingUriString: String?,
        existingRelativePath: String?,
    ): LyricsExportOutcome {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // Verify previously exported URI first.
            if (!existingUriString.isNullOrEmpty() && existingUriString.startsWith("content://")) {
                val existingUri = Uri.parse(existingUriString)
                if (contentUriExists(existingUri)) {
                    return LyricsExportOutcome(
                        exported = true,
                        uri = existingUriString,
                        filename = filename,
                        relativePath = existingRelativePath ?: musicRelativePath,
                    )
                }
            }

            // Try Music/Boycott Sub/ via MediaStore.Files first so .lrc sits alongside audio.
            val musicAttempt = tryInsertTextFile(
                collection = MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
                sourceFile = sourceFile,
                filename = filename,
                relativePath = musicRelativePath,
            )
            if (musicAttempt != null) {
                return LyricsExportOutcome(
                    exported = true,
                    uri = musicAttempt.toString(),
                    filename = filename,
                    relativePath = musicRelativePath,
                )
            }

            // Fallback on strict Android 11+ OEM builds that reject non-audio files in Music/.
            val downloadsRel = "Download/$folderName"
            val downloadsAttempt = tryInsertTextFile(
                collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
                sourceFile = sourceFile,
                filename = filename,
                relativePath = downloadsRel,
            )
            if (downloadsAttempt != null) {
                return LyricsExportOutcome(
                    exported = true,
                    uri = downloadsAttempt.toString(),
                    filename = filename,
                    relativePath = downloadsRel,
                    warning = "Device restricted non-audio files in Music/; saved .lrc to $downloadsRel instead.",
                )
            }

            return LyricsExportOutcome(
                exported = false,
                warning = "Audio exported, but device storage declined saving the .lrc sidecar.",
            )
        } else {
            @Suppress("DEPRECATION")
            val baseMusic = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)
            val dir = File(baseMusic, folderName)
            if (!dir.exists() && !dir.mkdirs()) {
                return LyricsExportOutcome(exported = false, warning = "Could not create lyrics folder.")
            }
            val dest = File(dir, filename)
            FileInputStream(sourceFile).use { input ->
                FileOutputStream(dest).use { output ->
                    input.copyTo(output, bufferSize = 32 * 1024)
                    output.flush()
                }
            }
            return LyricsExportOutcome(
                exported = true,
                uri = Uri.fromFile(dest).toString(),
                filename = filename,
                relativePath = musicRelativePath,
            )
        }
    }

    private fun tryInsertTextFile(
        collection: Uri,
        sourceFile: File,
        filename: String,
        relativePath: String,
    ): Uri? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val normalizedRel = ensureTrailingSlash(relativePath)

        findExistingMediaUri(
            collection = collection,
            displayName = filename,
            relativePath = normalizedRel,
        )?.let { return it }

        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, filename)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream")
            put(MediaStore.MediaColumns.RELATIVE_PATH, normalizedRel)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }

        val targetUri = try {
            contentResolver.insert(collection, values)
        } catch (_: Exception) {
            null
        } ?: return null

        return try {
            contentResolver.openOutputStream(targetUri, "w")?.use { output ->
                FileInputStream(sourceFile).use { input ->
                    input.copyTo(output, bufferSize = 32 * 1024)
                }
                output.flush()
            } ?: throw IOException("Unable to open lyrics output stream.")

            val publishValues = ContentValues().apply {
                put(MediaStore.MediaColumns.IS_PENDING, 0)
            }
            contentResolver.update(targetUri, publishValues, null, null)
            targetUri
        } catch (_: Exception) {
            try {
                contentResolver.delete(targetUri, null, null)
            } catch (_: Exception) {
            }
            null
        }
    }

    private fun findExistingMediaUri(
        collection: Uri,
        displayName: String,
        relativePath: String,
    ): Uri? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val projection = arrayOf(MediaStore.MediaColumns._ID)
        val selection = "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?"
        val args = arrayOf(displayName, relativePath)
        return try {
            contentResolver.query(collection, projection, selection, args, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val id = cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID))
                    ContentUris.withAppendedId(collection, id)
                } else {
                    null
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun contentUriExists(uri: Uri): Boolean {
        return try {
            contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns._ID),
                null,
                null,
                null,
            )?.use { cursor -> cursor.moveToFirst() } ?: false
        } catch (_: Exception) {
            false
        }
    }

    private fun ensureTrailingSlash(path: String): String {
        val clean = path.trim().trimStart('/')
        return if (clean.endsWith("/")) clean else "$clean/"
    }

    private fun isOutOfSpace(error: IOException): Boolean {
        val lower = error.message?.lowercase().orEmpty()
        return lower.contains("enospc") ||
            lower.contains("no space") ||
            lower.contains("not enough space") ||
            lower.contains("disk full")
    }
}
