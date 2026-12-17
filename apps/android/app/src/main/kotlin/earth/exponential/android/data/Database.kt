// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Index
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Upsert
import kotlinx.coroutines.flow.Flow

/** One cached HTTP answer (spec 8). The body is a file; the row keeps what eviction and offline search need. */
@Entity(tableName = "cache_entry", primaryKeys = ["key"], indices = [Index("siteId"), Index("lastAccess")])
data class CacheEntry(
    val key: String,
    val siteId: String,
    val userId: String,
    val url: String,
    val etag: String?,
    val contentType: String?,
    val file: String,
    val bytes: Long,
    val fetchedAt: Long,
    val lastAccess: Long,
    val pinned: Boolean,
    val isImage: Boolean,
    /** Name and plain text of a content answer, for offline search (spec R4). */
    val title: String? = null,
    val searchText: String? = null,
    val contentId: Int? = null,
    val locationId: Int? = null,
)

/** spec 5.3 Bookmark. */
@Entity(tableName = "bookmark", primaryKeys = ["siteId", "contentId"])
data class BookmarkEntity(
    val siteId: String,
    val contentId: Int,
    val locationId: Int?,
    val name: String,
    val classIdentifier: String,
    val addedAt: Long,
    val serverId: String? = null,
)

/** spec 5.3 DraftRef, plus the autosaved form (E3) and the pending save of the offline model (spec 8). */
@Entity(tableName = "draft", primaryKeys = ["siteId", "localId"])
data class DraftEntity(
    val siteId: String,
    /** "new-<uuid>" for content that exists only here, else "<contentId>". */
    val localId: String,
    val contentId: Int?,
    val version: Int?,
    val language: String?,
    val classIdentifier: String,
    val name: String,
    val modified: Long,
    val parentLocationId: Int?,
    val remoteId: String?,
    /** The form values as JSON (identifier -> value), autosaved every 5 s. */
    val formJson: String,
    val pendingSave: Boolean = false,
    val publishedVersion: Int? = null,
) {
    val localOnly: Boolean get() = contentId == null
}

/** An image of the E4 upload queue (spec 8: retry with backoff 5 s, 30 s, 2 min, 10 min; then manual). */
@Entity(tableName = "upload")
data class UploadEntity(
    @androidx.room.PrimaryKey val id: String,
    val siteId: String,
    val uri: String,
    val fileName: String,
    val mimeType: String,
    val name: String,
    val alt: String?,
    val parentLocationId: Int,
    val language: String?,
    val state: String,
    val attempts: Int,
    val nextAttemptAt: Long,
    val error: String?,
    val contentId: Int? = null,
)

@Dao
interface CacheDao {
    @Query("SELECT * FROM cache_entry WHERE `key` = :key")
    suspend fun get(key: String): CacheEntry?

    @Query("SELECT * FROM cache_entry WHERE `key` = :key")
    fun getBlocking(key: String): CacheEntry?

    @Upsert
    fun putBlocking(entry: CacheEntry)

    @Query("UPDATE cache_entry SET lastAccess = :now WHERE `key` = :key")
    fun touchBlocking(key: String, now: Long)

    @Query("UPDATE cache_entry SET fetchedAt = :now, lastAccess = :now WHERE `key` = :key")
    fun revalidatedBlocking(key: String, now: Long)

    @Query("SELECT COALESCE(SUM(bytes), 0) FROM cache_entry")
    fun totalBytesBlocking(): Long

    @Query("SELECT COALESCE(SUM(bytes), 0) FROM cache_entry")
    fun totalBytes(): Flow<Long>

    @Query("SELECT * FROM cache_entry WHERE pinned = 0 ORDER BY lastAccess ASC LIMIT :limit")
    fun oldestUnpinnedBlocking(limit: Int): List<CacheEntry>

    @Query("DELETE FROM cache_entry WHERE `key` = :key")
    fun deleteBlocking(key: String)

    @Query("SELECT * FROM cache_entry WHERE siteId = :siteId AND userId != 'anonymous'")
    suspend fun privateEntries(siteId: String): List<CacheEntry>

    @Query("SELECT * FROM cache_entry WHERE pinned = 0")
    suspend fun unpinned(): List<CacheEntry>

    @Query("SELECT * FROM cache_entry")
    suspend fun all(): List<CacheEntry>

    @Query("DELETE FROM cache_entry WHERE `key` IN (:keys)")
    suspend fun delete(keys: List<String>)

    @Query("UPDATE cache_entry SET pinned = :pinned WHERE `key` IN (:keys)")
    suspend fun setPinned(keys: List<String>, pinned: Boolean)

    @Query("SELECT * FROM cache_entry WHERE siteId = :siteId AND pinned = 1 AND contentId IS NOT NULL AND isImage = 0 ORDER BY title")
    fun pinnedContent(siteId: String): Flow<List<CacheEntry>>

    @Query("SELECT * FROM cache_entry WHERE siteId = :siteId AND pinned = 1")
    suspend fun pinnedEntries(siteId: String): List<CacheEntry>

    @Query(
        "SELECT * FROM cache_entry WHERE siteId = :siteId AND contentId IS NOT NULL AND isImage = 0 AND " +
            "(title LIKE '%' || :q || '%' OR searchText LIKE '%' || :q || '%') GROUP BY contentId ORDER BY fetchedAt DESC LIMIT 50",
    )
    suspend fun searchOffline(siteId: String, q: String): List<CacheEntry>

    @Query("SELECT COALESCE(SUM(bytes), 0) FROM cache_entry WHERE siteId = :siteId AND pinned = 1 AND (contentId = :contentId OR `key` IN (:extraKeys))")
    suspend fun pinnedBytes(siteId: String, contentId: Int, extraKeys: List<String>): Long
}

@Dao
interface BookmarkDao {
    @Query("SELECT * FROM bookmark WHERE siteId = :siteId ORDER BY addedAt DESC")
    fun observe(siteId: String): Flow<List<BookmarkEntity>>

    @Query("SELECT * FROM bookmark WHERE siteId = :siteId")
    suspend fun all(siteId: String): List<BookmarkEntity>

    @Query("SELECT COUNT(*) FROM bookmark WHERE siteId = :siteId AND contentId = :contentId")
    fun isBookmarked(siteId: String, contentId: Int): Flow<Int>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun put(bookmark: BookmarkEntity)

    @Query("DELETE FROM bookmark WHERE siteId = :siteId AND contentId = :contentId")
    suspend fun remove(siteId: String, contentId: Int)
}

@Dao
interface DraftDao {
    @Query("SELECT * FROM draft WHERE siteId = :siteId ORDER BY modified DESC")
    fun observe(siteId: String): Flow<List<DraftEntity>>

    @Query("SELECT * FROM draft WHERE siteId = :siteId AND localId = :localId")
    suspend fun get(siteId: String, localId: String): DraftEntity?

    @Query("SELECT * FROM draft WHERE pendingSave = 1 ORDER BY modified ASC")
    suspend fun pending(): List<DraftEntity>

    @Upsert
    suspend fun put(draft: DraftEntity)

    @Query("DELETE FROM draft WHERE siteId = :siteId AND localId = :localId")
    suspend fun remove(siteId: String, localId: String)
}

@Dao
interface UploadDao {
    @Query("SELECT * FROM upload WHERE siteId = :siteId ORDER BY nextAttemptAt")
    fun observe(siteId: String): Flow<List<UploadEntity>>

    @Query("SELECT * FROM upload WHERE state = 'queued' AND nextAttemptAt <= :now ORDER BY nextAttemptAt")
    suspend fun due(now: Long): List<UploadEntity>

    @Upsert
    suspend fun put(upload: UploadEntity)

    @Query("DELETE FROM upload WHERE id = :id")
    suspend fun remove(id: String)
}

@Database(entities = [CacheEntry::class, BookmarkEntity::class, DraftEntity::class, UploadEntity::class], version = 1, exportSchema = true)
abstract class AppDatabase : RoomDatabase() {
    abstract fun cache(): CacheDao
    abstract fun bookmarks(): BookmarkDao
    abstract fun drafts(): DraftDao
    abstract fun uploads(): UploadDao

    companion object {
        fun create(context: Context, inMemory: Boolean = false): AppDatabase =
            (if (inMemory) Room.inMemoryDatabaseBuilder(context, AppDatabase::class.java)
            else Room.databaseBuilder(context, AppDatabase::class.java, "exponential.db"))
                .fallbackToDestructiveMigration(dropAllTables = true)
                .build()
    }
}
