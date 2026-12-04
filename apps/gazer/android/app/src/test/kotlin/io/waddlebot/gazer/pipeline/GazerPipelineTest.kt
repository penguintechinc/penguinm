package io.waddlebot.gazer.pipeline

import android.view.Surface
import com.pedro.common.ConnectChecker
import com.pedro.encoder.input.sources.audio.AudioSource
import com.pedro.encoder.input.sources.video.VideoSource
import io.mockk.clearMocks
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import io.mockk.verifyOrder
import io.waddlebot.gazer.pigeon.GazerErrorCode
import io.waddlebot.gazer.pigeon.NativePipelineState
import io.waddlebot.gazer.pigeon.OutputOrientation
import io.waddlebot.gazer.pigeon.StatsSample
import io.waddlebot.gazer.pigeon.StreamConfig
import io.waddlebot.gazer.pigeon.StreamTarget
import io.waddlebot.gazer.pipeline.sources.AudioSourceFactory
import io.waddlebot.gazer.pipeline.sources.LibuvcVideoSource
import io.waddlebot.gazer.pipeline.sources.NegotiatedFormat
import io.waddlebot.gazer.pipeline.sources.OpenedUsbDevice
import io.waddlebot.gazer.pipeline.sources.UsbDeviceOpener
import io.waddlebot.gazer.pipeline.sources.UvcNativeBridge
import io.waddlebot.gazer.pipeline.sources.UvcOpenResult
import io.waddlebot.gazer.pipeline.sources.UvcPixelFormat
import io.waddlebot.gazer.pipeline.sources.UvcStreamStartException
import io.waddlebot.gazer.pipeline.sources.VideoSourceFactory
import org.junit.jupiter.api.Assertions.assertDoesNotThrow
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

class GazerPipelineTest {
    private lateinit var engine: StreamEngine
    private lateinit var videoSources: VideoSourceFactory
    private lateinit var audioSources: AudioSourceFactory
    private lateinit var listener: PipelineListener
    private lateinit var statsSampler: StatsSampler
    private lateinit var pipeline: GazerPipeline

    private val validConfig =
        StreamConfig(
            videoDeviceId = "camera:back",
            audioDeviceId = "audio:mic",
            width = 1280L,
            height = 720L,
            fps = 30L,
            videoBitrateKbps = 2000L,
            adaptiveBitrate = false,
            audioBitrateKbps = 128L,
            orientation = OutputOrientation.LANDSCAPE,
        )

    @BeforeEach
    fun setUp() {
        engine = mockk(relaxed = true)
        every { engine.prepareVideo(any(), any(), any(), any(), any()) } returns true
        every { engine.prepareAudio(any(), any(), any()) } returns true
        every { engine.hasCongestion(20f) } returns false
        every { engine.attachPreviewSurface(any(), any(), any()) } returns true
        every { engine.configurePipOverlay(any(), any(), any(), any()) } returns true
        videoSources = mockk(relaxed = true)
        every { videoSources.create(any()) } returns mockk<VideoSource>(relaxed = true)
        every { videoSources.negotiate(any(), any(), any(), any()) } answers {
            NegotiatedFormat(secondArg(), thirdArg(), arg(3))
        }
        audioSources = mockk(relaxed = true)
        every { audioSources.create(any()) } returns mockk<AudioSource>(relaxed = true)
        listener = mockk(relaxed = true)
        statsSampler = mockk(relaxed = true)
        pipeline =
            GazerPipeline(
                engineFactory = { _, _, _ -> engine },
                videoSources = videoSources,
                audioSources = audioSources,
                listener = listener,
                statsSampler = statsSampler,
            )
    }

    @Test
    fun `happy path from prepare through start to streaming`() {
        val result = pipeline.prepare(validConfig)
        assertTrue(result.ok)
        assertEquals(NativePipelineState.READY, pipeline.state)

        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        assertEquals(NativePipelineState.CONNECTING, pipeline.state)

        pipeline.onConnectionSuccess()
        assertEquals(NativePipelineState.STREAMING, pipeline.state)
        verify { listener.onState(NativePipelineState.STREAMING) }
    }

    @Test
    fun `connect failed maps the reason to a GazerErrorCode, reports it, and releases the engine`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))

        pipeline.onConnectionFailed("Connection timeout")

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        verify { listener.onState(NativePipelineState.ERROR, GazerErrorCode.RTMP_CONNECT_FAILED, "Connection timeout") }
        verify(exactly = 1) { engine.release() }
    }

    @Test
    fun `disconnect while streaming reports rtmpDisconnected and releases the engine`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()

        pipeline.onDisconnect()

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        verify { listener.onState(NativePipelineState.ERROR, GazerErrorCode.RTMP_DISCONNECTED, any()) }
        verify(exactly = 1) { engine.release() }
    }

    @Test
    fun `disconnect while connecting goes back to idle and releases the engine so USB fds never leak`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))

        pipeline.onDisconnect()

        assertEquals(NativePipelineState.IDLE, pipeline.state)
        assertNull(pipeline.activeVideoDeviceId)
        verify(exactly = 1) { engine.release() }
        verify { listener.onState(NativePipelineState.IDLE) }
    }

    @Test
    fun `the trailing disconnect after a failed connect keeps the error and never reports idle`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionFailed("Connection refused")
        clearMocks(listener, answers = false)

        // RootEncoder always follows a terminal onConnectionFailed with onDisconnect as it tears
        // the socket down. Reporting IDLE for it overwrites the failure Dart has already turned
        // into ReconnectingState: the status chip drops to "Idle" mid-reconnect and the Stop
        // button disappears, leaving no way to cancel the retry loop.
        pipeline.onDisconnect()

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        verify(exactly = 0) { listener.onState(NativePipelineState.IDLE) }
    }

    @Test
    fun `a late onDisconnect from a superseded generation's engine is dropped, not misread as idle`() {
        val checkers = mutableListOf<ConnectChecker>()
        val engine2 = mockk<StreamEngine>(relaxed = true)
        every { engine2.prepareVideo(any(), any(), any(), any(), any()) } returns true
        every { engine2.prepareAudio(any(), any(), any()) } returns true
        every { engine2.hasCongestion(20f) } returns false
        val engines = listOf(engine, engine2).iterator()
        pipeline =
            GazerPipeline(
                engineFactory = { checker, _, _ ->
                    checkers.add(checker)
                    engines.next()
                },
                videoSources = videoSources,
                audioSources = audioSources,
                listener = listener,
                statsSampler = statsSampler,
            )

        // Generation 1: connects, then fails terminally -- the engine is released and the real
        // GazerPipeline.onDisconnect() correctly stays quiet for the trailing callback (state is
        // already ERROR). RootEncoder can still deliver a *second*, delayed onDisconnect for this
        // same released engine well after that, once a reconnect retry has moved on.
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        val firstGenerationChecker = checkers[0]
        firstGenerationChecker.onConnectionFailed("Connection timeout")
        assertEquals(NativePipelineState.ERROR, pipeline.state)

        clearMocks(listener, answers = false)

        // The Dart-side reconnect retry re-prepares: a fresh engine, a fresh generation, moving
        // state to READY.
        pipeline.prepare(validConfig)
        assertEquals(NativePipelineState.READY, pipeline.state)

        // The late onDisconnect for the FIRST (already superseded) engine arrives only now. Keyed
        // on state alone (the pre-7c-fix behaviour) this would match neither wasStreaming nor
        // alreadyFailed and fall into the IDLE branch, overwriting the new session's READY state.
        firstGenerationChecker.onDisconnect()

        assertEquals(NativePipelineState.READY, pipeline.state)
        verify(exactly = 0) { listener.onState(NativePipelineState.IDLE) }
    }

    @Test
    fun `auth error reports rtmpAuthFailed, onAuthResult false, stops sampling, and releases the engine`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))

        pipeline.onAuthError()

        verify { listener.onAuthResult(false) }
        verify { listener.onState(NativePipelineState.ERROR, GazerErrorCode.RTMP_AUTH_FAILED, any()) }
        verify { statsSampler.stop() }
        verify(exactly = 1) { engine.release() }
    }

    @Test
    fun `auth success reports onAuthResult true`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))

        pipeline.onAuthSuccess()

        verify { listener.onAuthResult(true) }
    }

    @Test
    fun `setReTries(0) is always called after a successful prepare`() {
        pipeline.prepare(validConfig)

        verify { engine.setReTries(0) }
    }

    @Test
    fun `adaptive bitrate on invokes setVideoBitrateOnFly via BitrateAdapter on new bitrate`() {
        pipeline.prepare(validConfig.copy(adaptiveBitrate = true))
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()

        // VERIFIED (RootEncoder 2.8.1 BitrateAdapter): the listener only fires once its
        // internal sample counter reaches 5 - a single onNewBitrate tick is not enough with
        // the real BitrateAdapter, so this test drives the real accumulation threshold.
        repeat(5) { pipeline.onNewBitrate(1_500_000L) }

        verify { engine.setVideoBitrateOnFly(any()) }
    }

    @Test
    fun `adaptive bitrate off never calls setVideoBitrateOnFly from onNewBitrate`() {
        pipeline.prepare(validConfig.copy(adaptiveBitrate = false))
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()

        pipeline.onNewBitrate(1_500_000L)

        verify(exactly = 0) { engine.setVideoBitrateOnFly(any()) }
    }

    @Test
    fun `prepare with an invalid config returns a failed PrepareResult`() {
        val result = pipeline.prepare(validConfig.copy(width = 0L))

        assertFalse(result.ok)
        assertEquals(GazerErrorCode.ENCODER_FAILED, result.error)
    }

    @Test
    fun `prepareAudio failure returns audioSourceFailed and releases the engine`() {
        every { engine.prepareVideo(any(), any(), any(), any(), any()) } returns true
        every { engine.prepareAudio(any(), any(), any()) } returns false

        val result = pipeline.prepare(validConfig)

        assertFalse(result.ok)
        assertEquals(GazerErrorCode.AUDIO_SOURCE_FAILED, result.error)
        verify(exactly = 1) { engine.release() }
    }

    @Test
    fun `prepare still returns a failed result even if release throws during video-failure cleanup`() {
        every { engine.prepareVideo(any(), any(), any(), any(), any()) } returns false
        every { engine.release() } throws RuntimeException("boom")

        val result = pipeline.prepare(validConfig)

        assertFalse(result.ok)
        assertEquals(GazerErrorCode.ENCODER_FAILED, result.error)
    }

    @Test
    fun `prepare after an error path releases the previous engine and builds a fresh one`() {
        val engine2 = mockk<StreamEngine>(relaxed = true)
        every { engine2.prepareVideo(any(), any(), any(), any(), any()) } returns true
        every { engine2.prepareAudio(any(), any(), any()) } returns true
        every { engine2.hasCongestion(20f) } returns false
        val engines = listOf(engine, engine2).iterator()
        pipeline =
            GazerPipeline(
                engineFactory = { _, _, _ -> engines.next() },
                videoSources = videoSources,
                audioSources = audioSources,
                listener = listener,
                statsSampler = statsSampler,
            )

        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionFailed("Connection timeout")

        verify(exactly = 1) { engine.release() }

        val result = pipeline.prepare(validConfig)

        assertTrue(result.ok)
        verify(exactly = 0) { engine2.release() }
    }

    @Test
    fun `stop's blocked engine call does not hold the lock - a concurrent onDisconnect completes first`() {
        val stopStreamEnteredLatch = CountDownLatch(1)
        val proceedLatch = CountDownLatch(1)
        every { engine.stopStream() } answers {
            stopStreamEnteredLatch.countDown()
            proceedLatch.await(5, TimeUnit.SECONDS)
            true
        }
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()

        val stopError = AtomicReference<Throwable?>()
        val stopThread =
            Thread {
                try {
                    pipeline.stop()
                } catch (t: Throwable) {
                    stopError.set(t)
                }
            }
        stopThread.start()
        // stop() has already snapshotted+cleared the engine field and released the lock by the
        // time it calls the (now-blocked) engine.stopStream() - a concurrent onDisconnect() must
        // therefore be able to acquire the lock and complete immediately, proving no monitor is
        // held across the engine call.
        assertTrue(stopStreamEnteredLatch.await(5, TimeUnit.SECONDS))

        val disconnectCompleted = CountDownLatch(1)
        val disconnectError = AtomicReference<Throwable?>()
        val disconnectThread =
            Thread {
                try {
                    pipeline.onDisconnect()
                } catch (t: Throwable) {
                    disconnectError.set(t)
                } finally {
                    disconnectCompleted.countDown()
                }
            }
        disconnectThread.start()

        assertTrue(
            disconnectCompleted.await(2, TimeUnit.SECONDS),
            "onDisconnect() blocked - the lock was held across engine.stopStream()",
        )

        proceedLatch.countDown()
        stopThread.join(5_000)
        disconnectThread.join(5_000)

        assertNull(stopError.get())
        assertNull(disconnectError.get())
    }

    @Test
    fun `a listener that re-enters the pipeline synchronously from onState does not deadlock`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        every { listener.onState(NativePipelineState.ERROR, any(), any()) } answers {
            pipeline.stop()
        }

        pipeline.onConnectionFailed("Connection timeout")

        assertEquals(NativePipelineState.IDLE, pipeline.state)
    }

    @Test
    fun `start from the wrong state reports onState error unknown`() {
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))

        verify { listener.onState(NativePipelineState.ERROR, GazerErrorCode.UNKNOWN, any()) }
    }

    @Test
    fun `stop from any state returns to idle via stopping`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()

        pipeline.stop()

        assertEquals(NativePipelineState.IDLE, pipeline.state)
        verify { listener.onState(NativePipelineState.STOPPING) }
        verify { listener.onState(NativePipelineState.IDLE) }
        verify { engine.stopStream() }
        verify { engine.release() }
    }

    @Test
    fun `onConnectionStarted reports connecting`() {
        pipeline.prepare(validConfig)

        pipeline.onConnectionStarted("rtmp://example.com/live/key")

        assertEquals(NativePipelineState.CONNECTING, pipeline.state)
    }

    @Test
    fun `setVideoBitrate clamps to the 500 to 5000 kbps range`() {
        pipeline.prepare(validConfig)

        pipeline.setVideoBitrate(100)
        verify { engine.setVideoBitrateOnFly(500_000) }

        pipeline.setVideoBitrate(9000)
        verify { engine.setVideoBitrateOnFly(5_000_000) }
    }

    @Test
    fun `start hands the target's credentials to the engine before connecting`() {
        pipeline.prepare(validConfig)

        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key", username = "publisher", password = "secret"))

        verify { engine.setAuthorization("publisher", "secret") }
        verify { engine.startStream("rtmp://example.com/live/key") }
    }

    @Test
    fun `a second prepare releases the still-held engine before building a new one`() {
        // Without the snapshot-and-release at the top of prepare(), the first engine - holding a
        // configured MediaCodec and an open Camera2Source - is simply overwritten, and the *next*
        // session fails with a camera-in-use error. Only Dart's session epoch prevented this
        // before; releasing a superseded engine is resource hygiene, not policy.
        val engine2 = mockk<StreamEngine>(relaxed = true)
        every { engine2.prepareVideo(any(), any(), any(), any(), any()) } returns true
        every { engine2.prepareAudio(any(), any(), any()) } returns true
        val engines = listOf(engine, engine2).iterator()
        pipeline = pipelineWith { _, _, _ -> engines.next() }

        assertTrue(pipeline.prepare(validConfig).ok)
        verify(exactly = 0) { engine.release() }

        assertTrue(pipeline.prepare(validConfig).ok)

        assertEquals(NativePipelineState.READY, pipeline.state)
        verify(exactly = 1) { engine.release() }
        verify(exactly = 0) { engine2.release() }
    }

    @Test
    fun `a second prepare survives a superseded engine whose release throws`() {
        val engine2 = mockk<StreamEngine>(relaxed = true)
        every { engine2.prepareVideo(any(), any(), any(), any(), any()) } returns true
        every { engine2.prepareAudio(any(), any(), any()) } returns true
        every { engine.release() } throws RuntimeException("boom")
        val engines = listOf(engine, engine2).iterator()
        pipeline = pipelineWith { _, _, _ -> engines.next() }
        pipeline.prepare(validConfig)

        assertTrue(pipeline.prepare(validConfig).ok)
    }

    @Test
    fun `prepare's release of the superseded engine does not hold the lock`() {
        // R28: engine calls always happen outside the monitor. Blocking inside release() must not
        // stop a concurrent RootEncoder callback from acquiring the lock and completing.
        val releaseEntered = CountDownLatch(1)
        val proceed = CountDownLatch(1)
        every { engine.release() } answers {
            releaseEntered.countDown()
            proceed.await(5, TimeUnit.SECONDS)
        }
        val engine2 = mockk<StreamEngine>(relaxed = true)
        every { engine2.prepareVideo(any(), any(), any(), any(), any()) } returns true
        every { engine2.prepareAudio(any(), any(), any()) } returns true
        val engines = listOf(engine, engine2).iterator()
        pipeline = pipelineWith { _, _, _ -> engines.next() }
        pipeline.prepare(validConfig)

        val prepareThread = Thread { pipeline.prepare(validConfig) }
        prepareThread.start()
        assertTrue(releaseEntered.await(5, TimeUnit.SECONDS))

        val callbackCompleted = CountDownLatch(1)
        Thread {
            pipeline.onNewBitrate(1_000L)
            callbackCompleted.countDown()
        }.start()

        assertTrue(
            callbackCompleted.await(2, TimeUnit.SECONDS),
            "onNewBitrate() blocked - the lock was held across the superseded engine's release()",
        )
        proceed.countDown()
        prepareThread.join(5_000)
    }

    @Test
    fun `a throwing video source factory reports encoderFailed instead of escaping to Pigeon`() {
        every { videoSources.create(any()) } throws IllegalArgumentException("Unknown video device id: camera:back")

        // An escaping exception fails this test on its own - that is exactly the old behavior.
        val result = pipeline.prepare(validConfig)

        assertFalse(result.ok)
        assertEquals(GazerErrorCode.ENCODER_FAILED, result.error)
        assertEquals(NativePipelineState.ERROR, pipeline.state)
        verify { listener.onState(NativePipelineState.ERROR, GazerErrorCode.ENCODER_FAILED, any()) }
    }

    @Test
    fun `a throwing audio source factory reports audioSourceFailed instead of escaping to Pigeon`() {
        every { audioSources.create(any()) } throws IllegalArgumentException("Unknown audio device id: audio:mic")

        // An escaping exception fails this test on its own - that is exactly the old behavior.
        val result = pipeline.prepare(validConfig)

        assertFalse(result.ok)
        assertEquals(GazerErrorCode.AUDIO_SOURCE_FAILED, result.error)
        assertEquals(NativePipelineState.ERROR, pipeline.state)
    }

    @Test
    fun `a throwing engine factory reports encoderFailed instead of escaping to Pigeon`() {
        pipeline = pipelineWith { _, _, _ -> throw IllegalStateException("MediaCodec unavailable") }

        // An escaping exception fails this test on its own - that is exactly the old behavior.
        val result = pipeline.prepare(validConfig)

        assertFalse(result.ok)
        assertEquals(GazerErrorCode.ENCODER_FAILED, result.error)
        assertEquals(NativePipelineState.ERROR, pipeline.state)
    }

    @Test
    fun `a throwing startStream reports ERROR and releases the engine instead of escaping to Pigeon`() {
        // Left unguarded, this reaches Dart as a PlatformException while the pipeline sits at
        // CONNECTING with a leaked engine and a running sampler: the UI sticks in ConnectingState,
        // where canGoLive is false - unrecoverable without an app restart.
        every { engine.startStream(any()) } throws RuntimeException("rtmp://user:key@host refused")
        pipeline.prepare(validConfig)

        assertDoesNotThrow { pipeline.start(StreamTarget(url = "rtmp://example.com/live/key")) }

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        verify { listener.onState(NativePipelineState.ERROR, GazerErrorCode.RTMP_CONNECT_FAILED, any()) }
        verify { statsSampler.stop() }
        verify(exactly = 1) { engine.release() }
    }

    @Test
    fun `the detail of a start failure never carries the throwable's message`() {
        // RootEncoder embeds the target URL - and therefore the stream key - in its exception
        // messages, and `detail` is relayed to Dart and rendered in the UI.
        val details = mutableListOf<String?>()
        every { engine.startStream(any()) } throws RuntimeException("failed publishing to rtmp://host/live/SUPERSECRETKEY")
        val recordingPipeline = pipelineWith(listener = recordingListener(details)) { _, _, _ -> engine }
        recordingPipeline.prepare(validConfig)

        recordingPipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))

        assertTrue(details.isNotEmpty())
        details.forEach { assertFalse(it.orEmpty().contains("SUPERSECRETKEY")) }
    }

    @Test
    fun `a stats sampler that rejects start reports ERROR instead of escaping to Pigeon`() {
        // shutdown() makes ScheduledExecutorTicker.schedule able to throw RejectedExecutionException
        // on a shut-down executor, so a start() after a dispose() - reachable if the service is
        // destroyed while PigeonHostApiImpl.host still points at a stale binder - would escape to
        // Pigeon as a PlatformException, which is exactly what the start() guards exist to prevent.
        every { statsSampler.start() } throws RejectedExecutionException("executor shut down")
        pipeline.prepare(validConfig)

        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        verify { listener.onState(NativePipelineState.ERROR, GazerErrorCode.RTMP_CONNECT_FAILED, any()) }
        verify(exactly = 0) { engine.startStream(any()) }
        verify(exactly = 1) { engine.release() }
    }

    @Test
    fun `a start failure names the stage that actually failed`() {
        val details = mutableListOf<String?>()
        val recording = recordingListener(details)
        every { engine.setAuthorization(any(), any()) } throws RuntimeException("boom")
        val recordingPipeline = pipelineWith(listener = recording) { _, _, _ -> engine }
        recordingPipeline.prepare(validConfig)

        recordingPipeline.start(StreamTarget(url = "rtmp://example.com/live/key", username = "u", password = "p"))

        assertTrue(details.any { it.orEmpty().startsWith("setAuthorization failed") }, "actual details: $details")
    }

    @Test
    fun `a throwing setAuthorization reports ERROR instead of escaping to Pigeon`() {
        every { engine.setAuthorization(any(), any()) } throws RuntimeException("boom")
        pipeline.prepare(validConfig)

        assertDoesNotThrow { pipeline.start(StreamTarget(url = "rtmp://example.com/live/key", username = "u", password = "p")) }

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        verify(exactly = 0) { engine.startStream(any()) }
    }

    @Test
    fun `stop supersedes the generation so the released engine's trailing callback cannot overwrite IDLE`() {
        val checkers = mutableListOf<ConnectChecker>()
        pipeline =
            pipelineWith { checker, _, _ ->
                checkers.add(checker)
                engine
            }
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()

        pipeline.stop()
        assertEquals(NativePipelineState.IDLE, pipeline.state)
        clearMocks(listener, statsSampler, answers = false)

        // RootEncoder delivers onDisconnect as it tears the socket down, after stop() has already
        // reported IDLE. Without a generation bump in stop() this callback still passes isCurrent
        // and re-reports IDLE for a session that is already over - a spurious event Dart has to
        // absorb, and one that becomes an ERROR after IDLE as soon as the timing shifts.
        checkers.single().onDisconnect()

        assertEquals(NativePipelineState.IDLE, pipeline.state)
        verify(exactly = 0) { listener.onState(NativePipelineState.IDLE) }
        verify(exactly = 0) { listener.onState(NativePipelineState.ERROR, any(), any()) }
        verify(exactly = 0) { statsSampler.stop() }
    }

    @Test
    fun `dispose stops the pipeline and shuts the stats sampler's executor down`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))

        pipeline.dispose()

        assertEquals(NativePipelineState.IDLE, pipeline.state)
        verify { engine.release() }
        verify { statsSampler.shutdown() }
    }

    @Test
    fun `activeVideoDeviceId is set on a successful prepare and cleared on stop`() {
        assertNull(pipeline.activeVideoDeviceId)
        pipeline.prepare(validConfig)
        assertEquals("camera:back", pipeline.activeVideoDeviceId)

        pipeline.stop()
        assertNull(pipeline.activeVideoDeviceId)
    }

    @Test
    fun `activeVideoDeviceId is cleared on a terminal ConnectChecker failure`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionFailed("timeout")

        assertNull(pipeline.activeVideoDeviceId)
    }

    @Test
    fun `activeVideoDeviceId is cleared on disconnect while streaming and while connecting`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()
        pipeline.onDisconnect()
        assertNull(pipeline.activeVideoDeviceId)

        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onDisconnect()
        assertNull(pipeline.activeVideoDeviceId)
    }

    @Test
    fun `prepare calls videoSources onPrepared with the resolved video source after a successful prepareVideo`() {
        val source = mockk<VideoSource>(relaxed = true)
        every { videoSources.create(any()) } returns source

        pipeline.prepare(validConfig)

        verify { videoSources.onPrepared("camera:back", source) }
    }

    @Test
    fun `prepare reports uvcOpenFailed and releases the engine when onPrepared throws`() {
        every { videoSources.onPrepared(any(), any()) } throws IllegalStateException("camera busy")
        val uvcConfig = validConfig.copy(videoDeviceId = "camera:uvc:2")

        val result = pipeline.prepare(uvcConfig)

        assertFalse(result.ok)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, result.error)
        assertEquals(NativePipelineState.ERROR, pipeline.state)
        assertNull(pipeline.activeVideoDeviceId)
        verify(exactly = 1) { engine.release() }
        verify { listener.onState(NativePipelineState.ERROR, GazerErrorCode.UVC_OPEN_FAILED, any()) }
    }

    @Test
    fun `prepare uses the negotiated geometry, not the raw request, for prepareVideo`() {
        every { videoSources.negotiate("camera:uvc:2", 1280L, 720L, 30L) } returns NegotiatedFormat(640L, 480L, 24L)
        val uvcConfig = validConfig.copy(videoDeviceId = "camera:uvc:2")

        pipeline.prepare(uvcConfig)

        verify { engine.prepareVideo(width = 640, height = 480, bitrateBps = any(), fps = 24, rotation = any()) }
    }

    @Test
    fun `a successful prepare reports the negotiated geometry, not the raw request`() {
        every { videoSources.negotiate("camera:uvc:2", 1280L, 720L, 30L) } returns NegotiatedFormat(640L, 480L, 24L)
        val uvcConfig = validConfig.copy(videoDeviceId = "camera:uvc:2")

        val result = pipeline.prepare(uvcConfig)

        assertEquals(640L, result.negotiatedWidth)
        assertEquals(480L, result.negotiatedHeight)
        assertEquals(24L, result.negotiatedFps)
    }

    @Test
    fun `rotation is forced to 0 for a UVC device even when portrait orientation is requested`() {
        val uvcPortraitConfig = validConfig.copy(videoDeviceId = "camera:uvc:2", orientation = OutputOrientation.PORTRAIT)

        pipeline.prepare(uvcPortraitConfig)

        verify { engine.prepareVideo(width = any(), height = any(), bitrateBps = any(), fps = any(), rotation = 0) }
    }

    @Test
    fun `portrait orientation still rotates 90 for a phone camera`() {
        val portraitConfig = validConfig.copy(orientation = OutputOrientation.PORTRAIT)

        pipeline.prepare(portraitConfig)

        verify { engine.prepareVideo(width = any(), height = any(), bitrateBps = any(), fps = any(), rotation = 90) }
    }

    @Test
    fun `reportExternalFailure releases the engine, stops sampling, and reports the given code`() {
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()
        clearMocks(listener, statsSampler, answers = false)

        pipeline.reportExternalFailure(GazerErrorCode.USB_DETACHED, "USB capture device detached: camera:uvc:2")

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        assertNull(pipeline.activeVideoDeviceId)
        verify { engine.release() }
        verify { statsSampler.stop() }
        verify {
            listener.onState(
                NativePipelineState.ERROR,
                GazerErrorCode.USB_DETACHED,
                "USB capture device detached: camera:uvc:2",
            )
        }
    }

    @Test
    fun `reportExternalFailure is a no-op when the pipeline is already idle or in error`() {
        clearMocks(listener, statsSampler, answers = false)

        pipeline.reportExternalFailure(GazerErrorCode.USB_DETACHED, "irrelevant -- nothing was running")

        assertEquals(NativePipelineState.IDLE, pipeline.state)
        verify(exactly = 0) { listener.onState(any(), any(), any()) }
        verify(exactly = 0) { statsSampler.stop() }

        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionFailed("timeout")
        clearMocks(listener, statsSampler, engine, answers = false)

        pipeline.reportExternalFailure(GazerErrorCode.USB_DETACHED, "already failed")

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        verify(exactly = 0) { listener.onState(any(), any(), any()) }
        verify(exactly = 0) { statsSampler.stop() }
        verify(exactly = 0) { engine.release() }
    }

    @Test
    fun `reportExternalFailure supersedes the generation so late callbacks from the released engine are dropped`() {
        val checkers = mutableListOf<ConnectChecker>()
        pipeline =
            pipelineWith { checker, _, _ ->
                checkers.add(checker)
                engine
            }
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.reportExternalFailure(GazerErrorCode.USB_DETACHED, "detached")
        clearMocks(listener, answers = false)

        checkers.single().onConnectionSuccess()

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        verify(exactly = 0) { listener.onState(NativePipelineState.STREAMING) }
    }

    @Test
    fun `reportExternalFailure does not hold the lock across engine release`() {
        val releaseEntered = CountDownLatch(1)
        val proceed = CountDownLatch(1)
        every { engine.release() } answers {
            releaseEntered.countDown()
            proceed.await(5, TimeUnit.SECONDS)
        }
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()

        val failureThread = Thread { pipeline.reportExternalFailure(GazerErrorCode.USB_DETACHED, "detached") }
        failureThread.start()
        assertTrue(releaseEntered.await(5, TimeUnit.SECONDS))

        val callbackCompleted = CountDownLatch(1)
        Thread {
            pipeline.onNewBitrate(1_000L)
            callbackCompleted.countDown()
        }.start()

        assertTrue(
            callbackCompleted.await(2, TimeUnit.SECONDS),
            "onNewBitrate() blocked - the lock was held across reportExternalFailure engine.release()",
        )
        proceed.countDown()
        failureThread.join(5_000)
    }

    @Test
    fun `libuvc prepare negotiates geometry and pixel format, forces rotation 0, and sets activeVideoDeviceId`() {
        val opened =
            mockk<OpenedUsbDevice>(relaxed = true).apply {
                every { fd } returns 71
            }
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        every { bridge.open(71, 1280, 720, 30) } returns
            UvcOpenResult.Success(handle = 301L, width = 1280, height = 720, fps = 60, format = UvcPixelFormat.MJPEG)
        val libuvcSource = LibuvcVideoSource(1002, UsbDeviceOpener { opened }, bridge) { mockk(relaxed = true) }
        every { videoSources.create("usb:uvc:1002") } returns libuvcSource

        val config = validConfig.copy(videoDeviceId = "usb:uvc:1002", orientation = OutputOrientation.PORTRAIT)
        val result = pipeline.prepare(config)

        assertTrue(result.ok)
        assertEquals(1280L, result.negotiatedWidth)
        assertEquals(720L, result.negotiatedHeight)
        assertEquals(60L, result.negotiatedFps)
        assertEquals("MJPEG", result.negotiatedFormat)
        assertEquals("usb:uvc:1002", pipeline.activeVideoDeviceId)
        verify { engine.prepareVideo(width = 1280, height = 720, bitrateBps = any(), fps = 60, rotation = 0) }
    }

    @Test
    fun `libuvc prepare reports YUY2 format and clears activeVideoDeviceId on USB_DETACHED external failure`() {
        val opened =
            mockk<OpenedUsbDevice>(relaxed = true).apply {
                every { fd } returns 72
            }
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        every { bridge.open(72, 1280, 720, 30) } returns
            UvcOpenResult.Success(handle = 302L, width = 640, height = 480, fps = 30, format = UvcPixelFormat.YUY2)
        val libuvcSource = LibuvcVideoSource(1002, UsbDeviceOpener { opened }, bridge) { mockk(relaxed = true) }
        every { videoSources.create("usb:uvc:1002") } returns libuvcSource

        val result = pipeline.prepare(validConfig.copy(videoDeviceId = "usb:uvc:1002"))
        assertTrue(result.ok)
        assertEquals("YUY2", result.negotiatedFormat)

        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()
        pipeline.reportExternalFailure(GazerErrorCode.USB_DETACHED, "USB capture device detached: usb:uvc:1002")

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        assertNull(pipeline.activeVideoDeviceId)
        verify { listener.onState(NativePipelineState.ERROR, GazerErrorCode.USB_DETACHED, any()) }
    }

    @Test
    fun `libuvc prepare maps UVC_NO_USABLE_FORMAT and UVC_OPEN_FAILED without leaking the USB fd`() {
        val opened =
            mockk<OpenedUsbDevice>(relaxed = true).apply {
                every { fd } returns 73
            }
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        every { bridge.open(73, 1280, 720, 30) } returns
            UvcOpenResult.Failure(GazerErrorCode.UVC_NO_USABLE_FORMAT, "no usable mode")
        every { videoSources.create("usb:uvc:1002") } returns
            LibuvcVideoSource(1002, UsbDeviceOpener { opened }, bridge) { mockk(relaxed = true) }

        val noFmt = pipeline.prepare(validConfig.copy(videoDeviceId = "usb:uvc:1002"))
        assertFalse(noFmt.ok)
        assertEquals(GazerErrorCode.UVC_NO_USABLE_FORMAT, noFmt.error)
        assertNull(pipeline.activeVideoDeviceId)
        verify(exactly = 1) { opened.close() }

        every { videoSources.create("usb:uvc:1003") } returns
            LibuvcVideoSource(1003, UsbDeviceOpener { null }, bridge) { mockk(relaxed = true) }
        val openFailed = pipeline.prepare(validConfig.copy(videoDeviceId = "usb:uvc:1003"))
        assertFalse(openFailed.ok)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, openFailed.error)

        val throwingLibuvc = mockk<LibuvcVideoSource>(relaxed = true)
        every { throwingLibuvc.open(any(), any(), any()) } throws UnsatisfiedLinkError("missing so")
        every { videoSources.create("usb:uvc:1004") } returns throwingLibuvc
        val openThrew = pipeline.prepare(validConfig.copy(videoDeviceId = "usb:uvc:1004"))
        assertFalse(openThrew.ok)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, openThrew.error)
        verify(exactly = 1) { throwingLibuvc.release() }
    }

    @Test
    fun `libuvc prepare releases the opened native handle and USB fd when downstream prepare steps fail`() {
        fun makeLibuvc(handle: Long): Pair<OpenedUsbDevice, UvcNativeBridge> {
            val opened =
                mockk<OpenedUsbDevice>(relaxed = true).apply {
                    every { fd } returns 74
                }
            val bridge = mockk<UvcNativeBridge>(relaxed = true)
            every { bridge.open(74, 1280, 720, 30) } returns
                UvcOpenResult.Success(handle = handle, width = 1280, height = 720, fps = 30, format = UvcPixelFormat.MJPEG)
            every { videoSources.create("usb:uvc:1002") } returns
                LibuvcVideoSource(1002, UsbDeviceOpener { opened }, bridge) { mockk(relaxed = true) }
            return opened to bridge
        }

        // Failure in audioSources.create
        val (opened1, bridge1) = makeLibuvc(401L)
        every { audioSources.create(any()) } throws IllegalArgumentException("bad audio")
        val r1 = pipeline.prepare(validConfig.copy(videoDeviceId = "usb:uvc:1002"))
        assertFalse(r1.ok)
        verify(exactly = 1) { bridge1.close(401L) }
        verify(exactly = 1) { opened1.close() }

        // Restore audioSources, fail engineFactory
        every { audioSources.create(any()) } returns mockk<AudioSource>(relaxed = true)
        val (opened2, bridge2) = makeLibuvc(402L)
        val throwingEnginePipeline = pipelineWith { _, _, _ -> throw IllegalStateException("no codec") }
        val r2 = throwingEnginePipeline.prepare(validConfig.copy(videoDeviceId = "usb:uvc:1002"))
        assertFalse(r2.ok)
        verify(exactly = 1) { bridge2.close(402L) }
        verify(exactly = 1) { opened2.close() }

        // Fail prepareVideo
        val (opened3, bridge3) = makeLibuvc(403L)
        every { engine.prepareVideo(any(), any(), any(), any(), any()) } returns false
        val r3 = pipeline.prepare(validConfig.copy(videoDeviceId = "usb:uvc:1002"))
        assertFalse(r3.ok)
        verify(exactly = 1) { bridge3.close(403L) }
        verify(exactly = 1) { opened3.close() }

        // Fail prepareAudio
        val (opened4, bridge4) = makeLibuvc(404L)
        every { engine.prepareVideo(any(), any(), any(), any(), any()) } returns true
        every { engine.prepareAudio(any(), any(), any()) } returns false
        val r4 = pipeline.prepare(validConfig.copy(videoDeviceId = "usb:uvc:1002"))
        assertFalse(r4.ok)
        verify(exactly = 1) { bridge4.close(404L) }
        verify(exactly = 1) { opened4.close() }
    }

    @Test
    fun `UvcStreamStartException during startStream reports UVC_OPEN_FAILED and releases the engine`() {
        every { engine.startStream(any()) } throws UvcStreamStartException("uvc_start_streaming failed")
        pipeline.prepare(validConfig.copy(videoDeviceId = "usb:uvc:1002"))

        assertDoesNotThrow { pipeline.start(StreamTarget(url = "rtmp://example.com/live/key")) }

        assertEquals(NativePipelineState.ERROR, pipeline.state)
        assertNull(pipeline.activeVideoDeviceId)
        verify { listener.onState(NativePipelineState.ERROR, GazerErrorCode.UVC_OPEN_FAILED, any()) }
        verify { statsSampler.stop() }
        verify(exactly = 1) { engine.release() }
    }

    @Test
    fun `attachPreview rejects non-positive dimensions, IDLE, and ERROR without touching the engine`() {
        val surface = mockk<Surface>(relaxed = true)

        assertFalse(pipeline.attachPreview(surface, 1280, 720))
        pipeline.detachPreview()

        pipeline.prepare(validConfig)
        assertFalse(pipeline.attachPreview(surface, 0, 720))
        assertFalse(pipeline.attachPreview(surface, 1280, -1))

        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionFailed("timeout")
        assertFalse(pipeline.attachPreview(surface, 1280, 720))

        verify(exactly = 0) { engine.attachPreviewSurface(any(), any(), any()) }
        verify(exactly = 0) { engine.detachPreviewSurface(any()) }
    }

    @Test
    fun `attachPreview succeeds in READY, CONNECTING, and STREAMING and detachPreview is idempotent without stopping stream`() {
        val surface = mockk<Surface>(relaxed = true)
        pipeline.prepare(validConfig)

        assertTrue(pipeline.attachPreview(surface, 1280, 720))
        verify(exactly = 1) { engine.attachPreviewSurface(surface, 1280, 720) }
        pipeline.detachPreview()
        pipeline.detachPreview()
        verify(exactly = 1) { engine.detachPreviewSurface(surface) }
        assertEquals(NativePipelineState.READY, pipeline.state)

        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        assertTrue(pipeline.attachPreview(surface, 1280, 720))
        pipeline.onConnectionSuccess()
        assertEquals(NativePipelineState.STREAMING, pipeline.state)

        // Detaching while streaming leaves STREAMING intact.
        pipeline.detachPreview()
        assertEquals(NativePipelineState.STREAMING, pipeline.state)
        assertTrue(pipeline.attachPreview(surface, 1920, 1080))
        verify(exactly = 1) { engine.attachPreviewSurface(surface, 1920, 1080) }
        verify(exactly = 0) { engine.stopStream() }
    }

    @Test
    fun `attachPreview detaches a previous surface before attaching a different one and survives engine failure`() {
        val surfaceA = mockk<Surface>(relaxed = true)
        val surfaceB = mockk<Surface>(relaxed = true)
        pipeline.prepare(validConfig)
        assertTrue(pipeline.attachPreview(surfaceA, 1280, 720))

        assertTrue(pipeline.attachPreview(surfaceB, 1920, 1080))
        verifyOrder {
            engine.detachPreviewSurface(surfaceA)
            engine.attachPreviewSurface(surfaceB, 1920, 1080)
        }

        // Re-attaching the same surface (resize) updates in place without detaching first.
        assertTrue(pipeline.attachPreview(surfaceB, 640, 360))
        verify(exactly = 0) { engine.detachPreviewSurface(surfaceB) }
        verify(exactly = 1) { engine.attachPreviewSurface(surfaceB, 640, 360) }

        // Same-surface resize returning false clears tracked previewSurface so later detach is a no-op.
        every { engine.attachPreviewSurface(surfaceB, 320, 180) } returns false
        assertFalse(pipeline.attachPreview(surfaceB, 320, 180))
        pipeline.detachPreview()
        verify(exactly = 0) { engine.detachPreviewSurface(surfaceB) }

        // Engine returns false on fresh surface -> false returned, stream stays READY.
        every { engine.attachPreviewSurface(surfaceA, 640, 360) } returns false
        assertFalse(pipeline.attachPreview(surfaceA, 640, 360))
        assertEquals(NativePipelineState.READY, pipeline.state)

        // Engine throws -> caught defensively, returns false without disturbing pipeline.
        every { engine.attachPreviewSurface(surfaceA, 640, 360) } throws RuntimeException("egl failure")
        assertFalse(pipeline.attachPreview(surfaceA, 640, 360))
        assertEquals(NativePipelineState.READY, pipeline.state)

        // detachPreviewSurface throwing is swallowed defensively without crashing.
        every { engine.attachPreviewSurface(surfaceA, 1280, 720) } returns true
        every { engine.detachPreviewSurface(surfaceA) } throws RuntimeException("gl dead")
        assertTrue(pipeline.attachPreview(surfaceA, 1280, 720))
        pipeline.detachPreview()
        assertEquals(NativePipelineState.READY, pipeline.state)
    }

    @Test
    fun `stop, failStart, onDisconnect, reportExternalFailure, and superseded prepare auto-detach preview before release`() {
        val surface = mockk<Surface>(relaxed = true)

        // 1. stop()
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()
        assertTrue(pipeline.attachPreview(surface, 1280, 720))
        pipeline.stop()
        verifyOrder {
            engine.detachPreviewSurface(surface)
            engine.stopStream()
            engine.release()
        }

        // 2. reportExternalFailure() (USB detach)
        clearMocks(engine, answers = false)
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()
        assertTrue(pipeline.attachPreview(surface, 1280, 720))
        pipeline.reportExternalFailure(GazerErrorCode.USB_DETACHED, "detached")
        verifyOrder {
            engine.detachPreviewSurface(surface)
            engine.release()
        }

        // 3. onDisconnect() while streaming
        clearMocks(engine, answers = false)
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()
        assertTrue(pipeline.attachPreview(surface, 1280, 720))
        pipeline.onDisconnect()
        verifyOrder {
            engine.detachPreviewSurface(surface)
            engine.release()
        }

        // 4. failStart()
        clearMocks(engine, answers = false)
        every { engine.startStream(any()) } throws RuntimeException("connect fail")
        pipeline.prepare(validConfig)
        assertTrue(pipeline.attachPreview(surface, 1280, 720))
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        verifyOrder {
            engine.detachPreviewSurface(surface)
            engine.release()
        }

        // 5. superseded prepare()
        clearMocks(engine, answers = false)
        every { engine.startStream(any()) } returns Unit
        val engine2 = mockk<StreamEngine>(relaxed = true)
        every { engine2.prepareVideo(any(), any(), any(), any(), any()) } returns true
        every { engine2.prepareAudio(any(), any(), any()) } returns true
        val engines = listOf(engine, engine2).iterator()
        pipeline = pipelineWith { _, _, _ -> engines.next() }
        pipeline.prepare(validConfig)
        assertTrue(pipeline.attachPreview(surface, 1280, 720))
        pipeline.prepare(validConfig)
        verifyOrder {
            engine.detachPreviewSurface(surface)
            engine.release()
        }
    }

    @Test
    fun `attachPreview does not hold lock across engine call and detaches if stop races mid-attach`() {
        val surface = mockk<Surface>(relaxed = true)
        val attachEntered = CountDownLatch(1)
        val proceed = CountDownLatch(1)
        every { engine.attachPreviewSurface(surface, 1280, 720) } answers {
            attachEntered.countDown()
            proceed.await(5, TimeUnit.SECONDS)
            true
        }
        pipeline.prepare(validConfig)

        val attachResult = AtomicReference<Boolean>()
        val attachThread = Thread { attachResult.set(pipeline.attachPreview(surface, 1280, 720)) }
        attachThread.start()
        assertTrue(attachEntered.await(5, TimeUnit.SECONDS))

        // stop() must not block on attachPreviewSurface (R28) and supersedes the session.
        pipeline.stop()
        proceed.countDown()
        attachThread.join(5_000)

        assertEquals(false, attachResult.get())
        verify(exactly = 1) { engine.detachPreviewSurface(surface) }
    }

    @Test
    fun `attachPreview detaches when connection fails mid-attach and rejects non-attachable ERROR with live engine`() {
        val surface = mockk<Surface>(relaxed = true)
        val attachEntered = CountDownLatch(1)
        val proceed = CountDownLatch(1)
        every { engine.attachPreviewSurface(surface, 1280, 720) } answers {
            attachEntered.countDown()
            proceed.await(5, TimeUnit.SECONDS)
            true
        }
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))

        val attachResult = AtomicReference<Boolean>()
        val attachThread = Thread { attachResult.set(pipeline.attachPreview(surface, 1280, 720)) }
        attachThread.start()
        assertTrue(attachEntered.await(5, TimeUnit.SECONDS))

        // Connection failure nulls engine without incrementing generationCounter.
        pipeline.onConnectionFailed("refused")
        proceed.countDown()
        attachThread.join(5_000)

        assertEquals(false, attachResult.get())
        verify(exactly = 1) { engine.detachPreviewSurface(surface) }

        // Invalid start() while STREAMING moves state to ERROR while leaving engine non-null.
        clearMocks(engine, answers = false)
        every { engine.attachPreviewSurface(any(), any(), any()) } returns true
        every { engine.configurePipOverlay(any(), any(), any(), any()) } returns true
        pipeline.prepare(validConfig)
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()
        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        assertEquals(NativePipelineState.ERROR, pipeline.state)
        assertFalse(pipeline.attachPreview(surface, 1280, 720))
        verify(exactly = 0) { engine.attachPreviewSurface(any(), any(), any()) }
    }

    @Test
    fun `prepare with UVC primary and front or back PiP plus device mic configures PiP and tears down cleanly`() {
        val uvcSource = mockk<VideoSource>(relaxed = true)
        every { videoSources.create("usb:uvc:1") } returns uvcSource
        every { videoSources.negotiate("usb:uvc:1", 1280L, 720L, 30L) } returns NegotiatedFormat(1280L, 720L, 30L, "MJPEG")

        val frontPipConfig =
            validConfig.copy(
                videoDeviceId = "usb:uvc:1",
                audioDeviceId = "audio:mic",
                pipVideoDeviceId = "camera:front",
            )
        val result = pipeline.prepare(frontPipConfig)
        assertTrue(result.ok)
        verify(exactly = 1) { engine.prepareVideo(1280, 720, 2_000_000, 30, 0) }
        verify(exactly = 1) { engine.configurePipOverlay("camera:front", 1280, 720, 30) }
        verify(exactly = 1) { audioSources.create("audio:mic") }

        pipeline.start(StreamTarget(url = "rtmp://example.com/live/key"))
        pipeline.onConnectionSuccess()
        pipeline.stop()

        verifyOrder {
            engine.detachPipOverlay()
            engine.stopStream()
            engine.release()
        }
    }

    @Test
    fun `prepare rejects invalid PiP combinations and reports CAMERA_UNAVAILABLE when PiP configuration fails`() {
        // Non-UVC primary + PiP rejected loudly before creating sources/engines.
        val nonUvcWithPip = validConfig.copy(videoDeviceId = "camera:back", pipVideoDeviceId = "camera:front")
        val nonUvcResult = pipeline.prepare(nonUvcWithPip)
        assertFalse(nonUvcResult.ok)
        assertEquals(GazerErrorCode.ENCODER_FAILED, nonUvcResult.error)
        verify(exactly = 0) { engine.configurePipOverlay(any(), any(), any(), any()) }

        // Invalid PiP ID rejected loudly.
        val badPipId = validConfig.copy(videoDeviceId = "usb:uvc:1", pipVideoDeviceId = "camera:both")
        val badPipResult = pipeline.prepare(badPipId)
        assertFalse(badPipResult.ok)
        assertEquals(GazerErrorCode.ENCODER_FAILED, badPipResult.error)

        // PiP camera unavailable -> CAMERA_UNAVAILABLE and releases engine + source.
        val uvcSource = mockk<VideoSource>(relaxed = true)
        every { videoSources.create("camera:uvc:2") } returns uvcSource
        every { engine.configurePipOverlay("camera:back", 1280, 720, 30) } returns false
        val backPipConfig = validConfig.copy(videoDeviceId = "camera:uvc:2", pipVideoDeviceId = "camera:back")
        val unavailable = pipeline.prepare(backPipConfig)
        assertFalse(unavailable.ok)
        assertEquals(GazerErrorCode.CAMERA_UNAVAILABLE, unavailable.error)
        verify(exactly = 1) { engine.detachPipOverlay() }
        verify(exactly = 1) { engine.release() }
        verify(exactly = 1) { uvcSource.release() }

        // PiP configuration throw -> caught defensively, CAMERA_UNAVAILABLE + cleanup.
        clearMocks(engine, uvcSource, answers = false)
        every { engine.prepareVideo(any(), any(), any(), any(), any()) } returns true
        every { engine.prepareAudio(any(), any(), any()) } returns true
        every { engine.configurePipOverlay("camera:front", 1280, 720, 30) } throws RuntimeException("hal down")
        val thrown = pipeline.prepare(validConfig.copy(videoDeviceId = "camera:uvc:2", pipVideoDeviceId = "camera:front"))
        assertFalse(thrown.ok)
        assertEquals(GazerErrorCode.CAMERA_UNAVAILABLE, thrown.error)
        verify(exactly = 1) { engine.release() }
        verify(exactly = 1) { uvcSource.release() }
    }

    /**
     * Rebuilds [pipeline] with [engineFactory] and optionally a different [listener], keeping
     * every other collaborator from [setUp].
     */
    private fun pipelineWith(
        listener: PipelineListener = this.listener,
        engineFactory: (ConnectChecker, VideoSource, AudioSource) -> StreamEngine,
    ): GazerPipeline =
        GazerPipeline(
            engineFactory = engineFactory,
            videoSources = videoSources,
            audioSources = audioSources,
            listener = listener,
            statsSampler = statsSampler,
        )

    /**
     * A real [PipelineListener] appending every reported `detail` to [details] - used where a
     * test must assert on the actual strings that reach Dart rather than on a mock's arguments.
     */
    private fun recordingListener(details: MutableList<String?>): PipelineListener =
        object : PipelineListener {
            override fun onState(
                state: NativePipelineState,
                error: GazerErrorCode?,
                detail: String?,
            ) {
                details.add(detail)
            }

            override fun onStats(sample: StatsSample) = Unit

            override fun onAuthResult(ok: Boolean) = Unit
        }
}
