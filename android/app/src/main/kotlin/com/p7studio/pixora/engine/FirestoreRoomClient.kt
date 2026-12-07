package com.p7studio.pixora.engine

import com.google.firebase.Timestamp
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.QuerySnapshot
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.tasks.await

data class RoomDoc(
    val roomCode: String,
    val passHash: String,
    val creatorUid: String,
    val memberUids: List<String>,
    val updatedAtMs: Long = 0L,
)

data class ReleaseInfo(
    val latestVersionCode: Int = 0,
    val minSupportedVersionCode: Int = 0,
    val forceUpdate: Boolean = false,
    val databaseStopped: Boolean = false,
    val downloadUrl: String = "",
    val versionName: String = "",
    val notes: String = "",
    val forceMessage: String = "",
)

/**
 * Native Firestore access for the sync engine. Uses the (default) database —
 * never a named database id — and the exact collection/field contract.
 */
class FirestoreRoomClient(private val db: FirebaseFirestore = FirebaseFirestore.getInstance()) {

    fun roomRef(roomCode: String) = db.collection(COLLECTION_ROOMS).document(roomCode)

    fun observeRoomState(roomCode: String): Flow<Pair<RoomDoc?, Boolean>> = callbackFlow {
        val registration = roomRef(roomCode).addSnapshotListener { snapshot, _ ->
            if (snapshot == null) {
                trySend(null to false)
                return@addSnapshotListener
            }
            val fromCache = snapshot.metadata.isFromCache
            if (!snapshot.exists()) {
                trySend(null to fromCache)
            } else {
                trySend(parseRoom(snapshot) to fromCache)
            }
        }
        awaitClose { registration.remove() }
    }

    fun observeRelease(): Flow<ReleaseInfo?> = callbackFlow {
        val registration = db.collection(COLLECTION_CONFIG).document(DOC_RELEASE)
            .addSnapshotListener { snapshot, _ ->
                if (snapshot == null || !snapshot.exists()) {
                    trySend(null)
                    return@addSnapshotListener
                }
                trySend(parseRelease(snapshot))
            }
        awaitClose { registration.remove() }
    }

    fun observeUserBlocked(uid: String): Flow<Boolean?> = callbackFlow {
        val registration = db.collection(COLLECTION_USERS).document(uid)
            .addSnapshotListener { snapshot, _ ->
                if (snapshot == null || !snapshot.exists()) {
                    trySend(null)
                    return@addSnapshotListener
                }
                trySend(snapshot.getBoolean("blocked") ?: false)
            }
        awaitClose { registration.remove() }
    }

    fun observeSelfControl(roomCode: String, uid: String): Flow<Boolean?> = callbackFlow {
        val registration = roomRef(roomCode).collection(COLLECTION_CONTROLS).document(uid)
            .addSnapshotListener { snapshot, _ ->
                if (snapshot == null || !snapshot.exists()) {
                    trySend(null)
                    return@addSnapshotListener
                }
                trySend(snapshot.getBoolean("syncEnabled") ?: true)
            }
        awaitClose { registration.remove() }
    }

    fun observeControls(roomCode: String, uid: String): Flow<Map<String, Boolean>> = callbackFlow {
        val registration = roomRef(roomCode).collection(COLLECTION_CONTROLS)
            .whereArrayContains("memberUids", uid)
            .addSnapshotListener { snapshot, _ ->
                if (snapshot == null) {
                    trySend(emptyMap())
                    return@addSnapshotListener
                }
                val map = LinkedHashMap<String, Boolean>()
                snapshot.documents.forEach { doc ->
                    val target = doc.getString("targetUid") ?: doc.id
                    map[target] = doc.getBoolean("syncEnabled") ?: true
                }
                trySend(map)
            }
        awaitClose { registration.remove() }
    }

    suspend fun fetchRelease(): ReleaseInfo? {
        return try {
            val snapshot = db.collection(COLLECTION_CONFIG).document(DOC_RELEASE).get().await()
            if (!snapshot.exists()) null else parseRelease(snapshot)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    suspend fun fetchUserBlocked(uid: String): Boolean? {
        return try {
            val snapshot = db.collection(COLLECTION_USERS).document(uid).get().await()
            if (!snapshot.exists()) null else snapshot.getBoolean("blocked") ?: false
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Writes the caller's live and/or usage slot. Both slots always carry the
     * full memberUids list (self + partner) because the partner's list query
     * filters on memberUids arrayContains.
     */
    suspend fun publishTelemetry(
        roomCode: String,
        password: String,
        uid: String,
        memberUids: List<String>,
        livePayload: LiveTelemetryPayload,
        recentUsage: List<RecentAppUsage>,
        apps24h: List<RecentAppUsage>,
        includeLive: Boolean,
        includeUsage: Boolean,
    ): Result<Unit> {
        if (!includeLive && !includeUsage) return Result.success(Unit)
        val safeMembers = if (uid in memberUids) memberUids.take(MAX_ROOM_MEMBERS) else listOf(uid)
        return try {
            val room = roomRef(roomCode)
            if (includeLive && includeUsage) {
                val liveEnc = FolioCrypto.encrypt(FolioCrypto.encodeLivePayload(livePayload), roomCode, password)
                val usageEnc = FolioCrypto.encrypt(
                    FolioCrypto.encodeUsageHistory(
                        entries = recentUsage,
                        updatedAtMs = livePayload.updatedAtMs,
                        screenTime24hMs = livePayload.screenTime24hMs,
                        apps24h = apps24h,
                    ),
                    roomCode,
                    password,
                )
                val batch = db.batch()
                batch.set(
                    room.collection(COLLECTION_LIVE).document(uid),
                    mapOf(
                        "uid" to uid,
                        "memberUids" to safeMembers,
                        "enc" to liveEnc,
                        "updatedAt" to FieldValue.serverTimestamp(),
                    ),
                )
                batch.set(
                    room.collection(COLLECTION_USAGE).document(uid),
                    mapOf(
                        "uid" to uid,
                        "memberUids" to safeMembers,
                        "enc" to usageEnc,
                        "updatedAt" to FieldValue.serverTimestamp(),
                    ),
                )
                batch.commit().await()
            } else if (includeLive) {
                val liveEnc = FolioCrypto.encrypt(FolioCrypto.encodeLivePayload(livePayload), roomCode, password)
                room.collection(COLLECTION_LIVE).document(uid).set(
                    mapOf(
                        "uid" to uid,
                        "memberUids" to safeMembers,
                        "enc" to liveEnc,
                        "updatedAt" to FieldValue.serverTimestamp(),
                    ),
                ).await()
            } else {
                val usageEnc = FolioCrypto.encrypt(
                    FolioCrypto.encodeUsageHistory(
                        entries = recentUsage,
                        updatedAtMs = livePayload.updatedAtMs,
                        screenTime24hMs = livePayload.screenTime24hMs,
                        apps24h = apps24h,
                    ),
                    roomCode,
                    password,
                )
                room.collection(COLLECTION_USAGE).document(uid).set(
                    mapOf(
                        "uid" to uid,
                        "memberUids" to safeMembers,
                        "enc" to usageEnc,
                        "updatedAt" to FieldValue.serverTimestamp(),
                    ),
                ).await()
            }
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    suspend fun setMemberSyncControl(
        roomCode: String,
        targetUid: String,
        memberUids: List<String>,
        writerUid: String,
        syncEnabled: Boolean,
    ): Result<Unit> {
        return try {
            roomRef(roomCode).collection(COLLECTION_CONTROLS).document(targetUid).set(
                mapOf(
                    "targetUid" to targetUid,
                    "memberUids" to memberUids.distinct().take(MAX_ROOM_MEMBERS),
                    "syncEnabled" to syncEnabled,
                    "updatedBy" to writerUid,
                    "updatedAt" to FieldValue.serverTimestamp(),
                ),
            ).await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    /** Own slots → control doc → room doc (durable leave job target). */
    suspend fun leaveRoom(roomCode: String, uid: String): Result<Unit> {
        return try {
            val room = roomRef(roomCode)
            runCatching { room.collection(COLLECTION_LIVE).document(uid).delete().await() }
            runCatching { room.collection(COLLECTION_USAGE).document(uid).delete().await() }
            runCatching { room.collection(COLLECTION_CONTROLS).document(uid).delete().await() }
            db.runTransaction { tx ->
                val snapshot = tx.get(room)
                if (!snapshot.exists()) return@runTransaction null
                val members = (snapshot.get("memberUids") as? List<*>)?.mapNotNull { it as? String }.orEmpty()
                if (uid !in members) return@runTransaction null
                tx.delete(room)
                null
            }.await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    private fun parseRoom(snapshot: DocumentSnapshot): RoomDoc {
        val members = (snapshot.get("memberUids") as? List<*>)?.mapNotNull { it as? String }.orEmpty()
        return RoomDoc(
            roomCode = snapshot.id,
            passHash = snapshot.getString("passHash").orEmpty(),
            creatorUid = snapshot.getString("creatorUid").orEmpty(),
            memberUids = members,
            updatedAtMs = (snapshot.getTimestamp("updatedAt") ?: Timestamp.now()).toDate().time,
        )
    }

    private fun parseRelease(snapshot: DocumentSnapshot): ReleaseInfo {
        return ReleaseInfo(
            latestVersionCode = (snapshot.getLong("latestVersionCode") ?: 0L).toInt(),
            minSupportedVersionCode = (snapshot.getLong("minSupportedVersionCode") ?: 0L).toInt(),
            forceUpdate = snapshot.getBoolean("forceUpdate") ?: false,
            databaseStopped = snapshot.getBoolean("databaseStopped") ?: false,
            downloadUrl = snapshot.getString("downloadUrl").orEmpty().trim(),
            versionName = snapshot.getString("latestVersionName").orEmpty(),
            notes = snapshot.getString("releaseNotes").orEmpty(),
            forceMessage = snapshot.getString("forceMessage").orEmpty(),
        )
    }

    companion object {
        const val COLLECTION_ROOMS = "rooms"
        const val COLLECTION_LIVE = "live"
        const val COLLECTION_USAGE = "usage"
        const val COLLECTION_CONTROLS = "controls"
        const val COLLECTION_USERS = "users"
        const val COLLECTION_CONFIG = "app_config"
        const val DOC_RELEASE = "release"
        const val MAX_ROOM_MEMBERS = 2
    }
}
