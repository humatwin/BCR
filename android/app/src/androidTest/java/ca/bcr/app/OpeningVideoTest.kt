package ca.bcr.app

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import ca.bcr.app.opening.Opening
import ca.bcr.app.opening.OpeningVideo
import java.util.concurrent.atomic.AtomicBoolean
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class OpeningVideoTest {
    @get:Rule val rule = createAndroidComposeRule<ComponentActivity>()

    @Test fun missingFileDismissesWithoutWaitingForPlayback() {
        val dismissed = AtomicBoolean()
        rule.setContent {
            OpeningVideo(Opening.Playing, { error("Lecture inattendue") }, { dismissed.set(true) }, "absent.mp4")
        }
        rule.waitUntil(3_000) { dismissed.get() }
    }

    @Test fun touchSkipsTheLocalVideo() {
        val finished = AtomicBoolean()
        val failed = AtomicBoolean()
        rule.setContent {
            OpeningVideo(Opening.Playing, { finished.set(true) }, { failed.set(true) })
        }
        assertFalse(finished.get())
        rule.onNodeWithTag("opening").performClick()
        assertTrue(finished.get())
        assertFalse(failed.get())
    }
}
