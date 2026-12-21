// SPDX-License-Identifier: GPL-3.0-or-later

/// The page the music entry of the carousel opens: only a player that is actually playing opens the
/// live page directly; a cold or paused one goes through `loadingPage`, which gives the dash
/// immediate feedback while playback starts. Builds only the page it opens.
public func musicEntryPage(
    isPlaying: Bool,
    livePage: () -> any PageProvider,
    loadingPage: () -> any PageProvider
) -> any PageProvider {
    isPlaying ? livePage() : loadingPage()
}
