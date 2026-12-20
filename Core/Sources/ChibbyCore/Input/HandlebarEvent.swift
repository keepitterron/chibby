// SPDX-License-Identifier: GPL-3.0-or-later

/// Display mode of the instrument cluster.
public enum DashboardMode: Sendable {
    /// The cluster's own screens; it boots here and discards every projection.
    case huMode

    /// The cluster renders projected frames and reports handlebar presses.
    case sabMode
}

/// What a FunctionNotification reports.
public enum HandlebarEvent: Equatable, Sendable {
    /// Handlebar button press (codes 1...8).
    case buttonPressed(FunctionId)

    /// The cluster switched display mode (codes 9 and 10).
    case modeChanged(DashboardMode)
}
