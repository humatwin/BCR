package ca.bcr.app

import ca.bcr.app.opening.Opening
import ca.bcr.app.opening.OpeningViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class OpeningTest {
    @Before fun prepare() = Dispatchers.setMain(StandardTestDispatcher())
    @After fun reset() = Dispatchers.resetMain()

    @Test fun reducedMotionOrRestorationSkipsPlayback() {
        for ((reduced, restored) in listOf(
            true to false, false to true,
        )) {
            val model = OpeningViewModel()
            model.start(reduced, restored)
            assertEquals(Opening.Done, model.state.value)
        }
    }

    @Test fun tapAndCompletionOnlyStartOneFade() = runTest {
        val model = OpeningViewModel()
        model.start(false, false)
        assertEquals(Opening.Playing, model.state.value)
        model.finish()
        advanceTimeBy(349)
        model.finish()
        assertEquals(Opening.Fading, model.state.value)
        advanceTimeBy(1)
        runCurrent()
        assertEquals(Opening.Done, model.state.value)
    }

    @Test fun stalledPlaybackStopsAtFiveSecondsEvenDuringFade() = runTest {
        for (lateTouch in listOf(false, true)) {
            val model = OpeningViewModel()
            model.start(false, false)
            advanceTimeBy(4_999)
            assertEquals(Opening.Playing, model.state.value)
            if (lateTouch) model.finish()
            advanceTimeBy(1)
            runCurrent()
            assertEquals(Opening.Done, model.state.value)
        }
    }

    @Test fun decoderErrorOrBackgroundCancelsAndCannotReplay() = runTest {
        val model = OpeningViewModel()
        model.start(false, false)
        model.dismiss()
        model.start(false, false)
        model.finish()
        assertEquals(Opening.Done, model.state.value)
        advanceTimeBy(6_000)
        assertEquals(Opening.Done, model.state.value)
    }
}
