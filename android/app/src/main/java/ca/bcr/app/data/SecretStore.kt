package ca.bcr.app.data

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.io.IOException
import java.security.GeneralSecurityException
import java.security.KeyStore
import java.security.ProviderException
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Petites valeurs privées de l’app : session, dossier d’admission, mode choisi. Appels bloquants. */
internal interface SecretStore {
    /** `null` si la valeur est absente ou illisible. */
    fun read(name: String): String?

    /** Remplace la valeur d’un seul coup, ou lance [Failure.Storage] sans toucher à l’ancienne. */
    fun write(name: String, value: String)

    /** Lance [Failure.Storage] si la valeur est encore là. */
    fun delete(name: String)
}

/**
 * AES-GCM avec une clé du Keystore qui ne quitte pas l’appareil. Les fichiers sont hors des
 * sauvegardes. Le nom est authentifié : un fichier ne peut pas en remplacer un autre.
 */
internal class KeystoreStore(private val directory: File, private val alias: String) : SecretStore {
    @Synchronized
    override fun read(name: String): String? {
        val file = file(name)
        if (!file.exists() && !File(file.path + ".new").exists()) return null
        return try {
            val bytes = AtomicFile(file).readFully()
            val key = key() ?: return discard(name)
            if (bytes.size <= NonceBytes) return discard(name)
            val cipher = Cipher.getInstance(Transformation)
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TagBits, bytes, 0, NonceBytes))
            cipher.updateAAD(name.toByteArray())
            String(cipher.doFinal(bytes, NonceBytes, bytes.size - NonceBytes), Charsets.UTF_8)
        } catch (_: AEADBadTagException) {
            discard(name)
        } catch (_: GeneralSecurityException) {
            null // Panne du Keystore : la valeur reste isolée, la personne se reconnecte.
        } catch (_: ProviderException) {
            null
        } catch (_: IOException) {
            null
        }
    }

    @Synchronized
    override fun write(name: String, value: String) {
        try {
            directory.mkdirs()
            val cipher = Cipher.getInstance(Transformation)
            cipher.init(Cipher.ENCRYPT_MODE, key() ?: create())
            cipher.updateAAD(name.toByteArray())
            val bytes = cipher.iv + cipher.doFinal(value.toByteArray())
            val file = AtomicFile(file(name))
            val output = file.startWrite()
            try {
                output.write(bytes)
                file.finishWrite(output)
            } catch (error: IOException) {
                file.failWrite(output)
                throw error
            }
        } catch (_: GeneralSecurityException) {
            throw Failure.Storage()
        } catch (_: ProviderException) {
            throw Failure.Storage()
        } catch (_: IOException) {
            throw Failure.Storage()
        }
    }

    @Synchronized
    override fun delete(name: String) {
        val file = file(name)
        AtomicFile(file).delete()
        if (file.exists()) throw Failure.Storage()
    }

    private fun discard(name: String): String? {
        AtomicFile(file(name)).delete()
        return null
    }

    private fun file(name: String) = File(directory, name)

    private fun key(): SecretKey? =
        KeyStore.getInstance(Provider).apply { load(null) }.getKey(alias, null) as? SecretKey

    private fun create(): SecretKey = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, Provider).run {
        init(
            KeyGenParameterSpec.Builder(
                alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        generateKey()
    }

    private companion object {
        const val Provider = "AndroidKeyStore"
        const val Transformation = "AES/GCM/NoPadding"
        const val NonceBytes = 12
        const val TagBits = 128
    }
}
