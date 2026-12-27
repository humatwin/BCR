package ca.bcr.app

import androidx.test.platform.app.InstrumentationRegistry
import ca.bcr.app.data.KeystoreStore
import java.io.File
import java.security.KeyStore
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

/** Vrai Keystore de l’appareil, dans un dossier et sous une clé réservés à l’essai. */
class KeystoreStoreTest {
    private val folder = File(InstrumentationRegistry.getInstrumentation().targetContext.noBackupFilesDir, "essai")
    private val store = KeystoreStore(folder, Alias)

    @After fun clean() {
        folder.deleteRecursively()
        keys().deleteEntry(Alias)
    }

    private fun keys() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    @Test fun valuesAreEncryptedReplacedAndErased() {
        assertNull(store.read("session"))
        store.write("session", "jeton-très-secret")
        val first = File(folder, "session").readBytes()
        assertFalse(String(first, Charsets.ISO_8859_1).contains("jeton"))
        assertEquals("jeton-très-secret", KeystoreStore(folder, Alias).read("session"))
        store.write("session", "jeton-très-secret")
        assertFalse("Un nouveau nonce à chaque écriture.", first.contentEquals(File(folder, "session").readBytes()))
        store.delete("session")
        assertNull(store.read("session"))
        assertArrayEquals(emptyArray<String>(), folder.list())
    }

    @Test fun alteredSwappedOrOrphanedFilesAreDiscarded() {
        store.write("session", "a")
        File(folder, "session").copyTo(File(folder, "pending"))
        assertNull("Un fichier ne peut pas en remplacer un autre.", store.read("pending"))
        val file = File(folder, "session")
        file.writeBytes(file.readBytes().also { it[it.size - 1] = (it.last() + 1).toByte() })
        assertNull(store.read("session"))
        assertFalse(file.exists())
        store.write("session", "b")
        keys().deleteEntry(Alias)
        assertNull(store.read("session"))
        store.write("session", "c")
        assertEquals("c", store.read("session"))
    }

    private companion object { const val Alias = "bcr.essai" }
}
