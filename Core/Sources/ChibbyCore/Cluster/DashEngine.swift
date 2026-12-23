// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The dash UI in one object: the carousel, its pages, the modal layer and the
/// mirror the phone draws.
///
/// Create one at launch. With no bike it runs in **preview**: the pages render into ``mirror`` only
/// and mirror taps (``press(_:renderToken:)``) navigate them, so the rider can try the dash at home.
/// ``attach(session:)`` hands it a started ``DashSession``: the stack starts over from the carousel,
/// handlebar presses arrive from the session's events, and frames are written whenever the dash
/// shows the phone's screen. While the bike shows its own screens (HU mode) nothing is written and
/// the mirror is ``MirrorState/clusterOwnsScreen(handoverPending:grantOverdue:)``.
/// ``detach()`` goes back to preview; it never stops the session, which stays the caller's.
///
/// Button to media action: the page on top owns it and turns a press into a ``MusicControl`` call. Every
/// page answers `VOLUME_MUTE` with play/pause; the engine never talks to the player itself.
///
/// Every call returns at once and is carried out in the order it was made, one at a time.
public final class DashEngine: @unchecked Sendable {

    /// Every state change the phone draws.
    public let mirror = ProjectionMirror()

    public let manager: BaseStateManager

    private enum Command: Sendable {
        case start(BaseStateManager.Target, resetStack: Bool)
        case press(FunctionId, sequence: UInt64, renderToken: UInt64?)
        case event(DashEvent)
        case tick
        case invalidate
        case requestHandover(DashSession)
        case postPopUp(QueuedPopUp)
        case dismissPopUp
        case barrier(@Sendable () -> Void)
    }

    private let weather: (any WeatherPageSource)?
    private let now: @Sendable () -> Date
    private let commands: AsyncStream<Command>.Continuation
    private var worker: Task<Void, Never>?
    private var watchers: [Task<Void, Never>] = []

    private let lock = NSLock()
    private var session: DashSession?
    private var sessionEvents: Task<Void, Never>?

    /// - Parameters:
    ///   - musicControl: the phone's player; `nil` leaves the music page silent.
    ///   - weather: the weather the weather page shows; `nil` leaves it on standby.
    ///   - clock: drives popup expiry; the session's own clock when attached to one.
    ///   - text: the words written on the dash.
    ///   - entries: the carousel in the rider's order; `nil` shows weather, music, playlists and
    ///     volume. Playlists shows only while the player has some, volume only while the player can
    ///     control it.
    public convenience init(
        musicControl: (any MusicControl)?,
        weather: (any WeatherPageSource)?,
        clock: any SessionClock = SystemClock(),
        text: any ClusterTextResolver = EnglishClusterText(),
        now: @escaping @Sendable () -> Date = { Date() },
        entries: [RootMenuItem]? = nil
    ) {
        let factory = DefaultPageProviderFactory(
            music: musicControl, weather: weather, copy: text, now: now, entries: entries
        )
        self.init(factory: factory, musicControl: musicControl, weather: weather, clock: clock, now: now)
    }

    /// An engine over any set of pages.
    public init(
        factory: any PageProviderFactory,
        musicControl: (any MusicControl)? = nil,
        weather: (any WeatherPageSource)? = nil,
        clock: any SessionClock = SystemClock(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.weather = weather
        self.now = now
        let mirror = self.mirror
        let manager = BaseStateManager(
            rootPageFactory: { factory.createRootMenuPage() },
            mirror: mirror,
            clock: clock,
            interruptSource: factory.createInterruptSource()
        )
        self.manager = manager

        let (stream, continuation) = AsyncStream.makeStream(of: Command.self)
        commands = continuation
        worker = Task {
            for await command in stream {
                await Self.run(command, manager: manager, mirror: mirror)
            }
        }
        continuation.yield(.start(.preview, resetStack: true))

        // Data changes repaint the page on top; each source says when it changed.
        for changes in [musicControl?.changes(), weather?.changes()].compactMap({ $0 }) {
            watchers.append(Task { [weak self] in
                for await _ in changes {
                    guard let self else { return }
                    self.invalidate()
                }
            })
        }
    }

    deinit {
        commands.finish()
        sessionEvents?.cancel()
        watchers.forEach { $0.cancel() }
    }

    // MARK: State

    /// What the phone draws now.
    public var mirrorState: MirrorState { mirror.state }

    /// What the phone draws: the current state, then every change.
    public func mirrorUpdates() -> AsyncStream<MirrorState> {
        mirror.updates()
    }

    /// The session frames go to, or `nil` in preview.
    public var attachedSession: DashSession? {
        lock.synchronized { session }
    }

    /// The forecast the weather page reads aloud or the phone lists, hour by hour.
    public func forecast() -> [WeatherForecastLine] {
        WeatherForecastScript.lines(for: weather?.currentWeather, now: now())
    }

    // MARK: Lifecycle

    /// Projects to `session` from now on, starting over from the carousel. Call it after
    /// ``DashSession/start()``; the session keeps running when the engine lets go of it.
    public func attach(session: DashSession) {
        // Subscribed here, so no press made after this call is missed.
        let events = session.events()
        let forwarder = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                self.receive(event)
            }
        }
        let previous: Task<Void, Never>? = lock.synchronized {
            defer {
                self.session = session
                sessionEvents = forwarder
            }
            return sessionEvents
        }
        previous?.cancel()
        commands.yield(.start(.dash(session), resetStack: true))
    }

    /// Back to preview, from the carousel. The session is not stopped.
    public func detach() {
        let previous: Task<Void, Never>? = lock.synchronized {
            defer {
                session = nil
                sessionEvents = nil
            }
            return sessionEvents
        }
        previous?.cancel()
        commands.yield(.start(.preview, resetStack: true))
    }

    // MARK: Inputs

    /// A tap on the mirror: delivered to the page on top exactly like the handlebar button
    /// `functionId`. With `renderToken` (the ``MirrorProjection/renderToken`` the tap was made on)
    /// a tap on a page that has since changed is dropped.
    public func press(_ functionId: FunctionId, renderToken: UInt64? = nil) {
        commands.yield(.press(functionId, sequence: manager.nextPressSequence(), renderToken: renderToken))
    }

    /// A tap on one of the actions of the mirrored page.
    public func press(_ action: MirrorAction, on projection: MirrorProjection) {
        guard action.enabled else { return }
        press(action.functionId, renderToken: projection.renderToken)
    }

    /// Call on every regular wake (every Bluetooth event, every timer): catches up the session's
    /// timers, the grant and the expiry of the modal.
    public func tick() {
        attachedSession?.tick()
        commands.yield(.tick)
    }

    /// Repaints the page on top: the data behind it changed.
    public func invalidate() {
        commands.yield(.invalidate)
    }

    /// Asks the bike for its screen back, for a rider looking at the bike's own screens.
    public func requestHandover() {
        guard let session = attachedSession else { return }
        commands.yield(.requestHandover(session))
    }

    /// Puts `popUp` over the page, preempting a lower priority one.
    public func post(_ popUp: QueuedPopUp) {
        commands.yield(.postPopUp(popUp))
    }

    public func dismissPopUp() {
        commands.yield(.dismissPopUp)
    }

    /// Waits until every call made before this one has been carried out.
    public func settle() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            commands.yield(.barrier { continuation.resume() })
        }
        await manager.settle()
    }

    // MARK: Internals

    private func receive(_ event: DashEvent) {
        if case .buttonPressed(let functionId) = event {
            commands.yield(.press(functionId, sequence: manager.nextPressSequence(), renderToken: nil))
        } else {
            commands.yield(.event(event))
        }
    }

    private static func run(_ command: Command, manager: BaseStateManager, mirror: ProjectionMirror) async {
        switch command {
        case .start(let target, let resetStack):
            await manager.start(target, resetStack: resetStack)
        case .press(let functionId, let sequence, let renderToken):
            await manager.press(functionId, sequence: sequence, renderToken: renderToken)
        case .event(let event):
            switch event {
            case .modeChanged:
                await manager.refreshGrant()
            case .sabModeNotGranted:
                await manager.refreshGrant()
                mirror.publishGrantOverdue()
            case .buttonPressed, .screenWriteFailed:
                // Presses arrive as `.press`; a failed repaint is repaired by the next frame.
                break
            }
        case .tick:
            await manager.tick()
        case .invalidate:
            await manager.invalidate()
        case .requestHandover(let session):
            guard manager.grant == .none else { return }
            mirror.markHandoverRequested()
            await session.requestSabMode()
        case .postPopUp(let popUp):
            await manager.postPopUp(popUp)
        case .dismissPopUp:
            await manager.dismissPopUp()
        case .barrier(let done):
            done()
        }
    }
}
