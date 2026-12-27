package ca.bcr.app.reels

import ca.bcr.app.FakeClips
import ca.bcr.app.Loop
import ca.bcr.app.data.Failure
import ca.bcr.app.data.LocalizedName
import ca.bcr.app.journal.JournalClip
import ca.bcr.app.journal.JournalCover
import ca.bcr.app.journal.JournalEdition
import kotlinx.coroutines.runBlocking
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class ClipTest {
    @get:Rule internal val loop = Loop()
    private val server get() = loop.server
    private val id = FakeClips.id(1)
    private fun link() = ClipLink(loop.rig.client, "https://essai.supabase.co/".toHttpUrl(), loop.time::get)

    @Test fun aSignedLinkIsReusedOnlyWhileItIsValid() = runBlocking {
        val link = link()
        val first = link.sign(id, ClipPart.Video)
        loop.time.addAndGet(44_000)
        assertEquals(first, link.sign(id, ClipPart.Video))
        assertEquals(1, server.count("bcr_highlight_url_v1"))
        link.sign(id, ClipPart.Poster)
        assertEquals("l’affiche a son propre lien", 2, server.count("bcr_highlight_url_v1"))
        loop.time.addAndGet(1_000)
        link.sign(id, ClipPart.Video)
        assertEquals(3, server.count("bcr_highlight_url_v1"))
        assertTrue("lecture publique, sans jeton", server.calls.toList().all { it.bearer == null })
    }

    @Test fun onlyTheRequestedFileOfThisProjectIsAccepted() {
        val link = link()
        val good = "https://essai.supabase.co/storage/v1/object/sign/bcr-clips/$id/clip.mp4?token=x"
        assertEquals(good, link.accept(good, id, ClipPart.Video))
        for (bad in listOf(
            good.replace("https", "http"), good.replace("essai.", "ailleurs."), good.replace(".co/", ".co:444/"),
            good.replace("//", "//a:b@"), good.replace("bcr-clips", "bcr-avatars"), good.replace(id, FakeClips.id(2)),
            good.replace("clip.mp4", "poster.webp"), good.replace("/sign/", "/public/"), "file:///data/x", "",
        )) assertNull(bad, link.accept(bad, id, ClipPart.Video))
        assertNull("sans signature, l’adresse ne porte aucun jeton", link.plain(id, ClipPart.Poster).toHttpUrl().query)
    }

    @Test fun aRemovedOrMalformedHighlightIsRefused() = runBlocking {
        val link = link()
        server.clips.removed += id
        val removed = runCatching { link.sign(id, ClipPart.Video) }.exceptionOrNull()
        assertEquals(404, (removed as Failure.Http).status)
        server.clips.removed.clear()
        link.sign(id, ClipPart.Video)
        val before = server.calls.size
        assertTrue(runCatching { link.sign("../secret", ClipPart.Video) }.exceptionOrNull() is Failure.Format)
        assertEquals("rien n’est demandé pour un identifiant invalide", before, server.calls.size)
    }

    @Test fun anEditionPlaysItsHighlightsInOrder() {
        fun clip(n: Int) = Clip(FakeClips.id(n), LocalizedName("T", "T"))
        val name = LocalizedName("M", "M")
        fun edition(cover: Clip?, vararg clips: Clip) =
            JournalEdition("2026-12-01", name, name, cover = JournalCover(clip = cover), highlights = clips.map { JournalClip(it) })
        assertEquals(listOf(clip(3), clip(1), clip(2)), edition(clip(3), clip(1), clip(2)).reels)
        assertEquals(listOf(clip(1), clip(2)), edition(clip(2), clip(1), clip(2), clip(1)).reels)
        assertEquals(emptyList<Clip>(), edition(Clip("../x", name)).reels)
    }
}
