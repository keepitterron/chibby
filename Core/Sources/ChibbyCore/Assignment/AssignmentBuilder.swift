// SPDX-License-Identifier: GPL-3.0-or-later

/// Builds the standard assignment batch.
public enum AssignmentBuilder {

    /// The eight functions registered with the default mode, in registration order.
    public static let standardFunctions: [FunctionId] = [
        .previous, .next, .back, .select, .volumeMute, .menu, .modeSab, .modeHu,
    ]

    /// The 17 palette slots that get registered: every colour except `pureWhite` and `pureBlack`,
    /// which are fixed cluster colours.
    public static let paletteSlots: [ColorId] = ColorId.allCases.filter { $0 != .pureWhite && $0 != .pureBlack }

    /// The standard sequence, request ids 1, 2, 3, ... in order:
    /// 2 HID records (volume up, volume down), 8 function records, then 17 colour records
    /// (27 records in all, or 10 without colours).
    ///
    /// - Parameters:
    ///   - includeColors: `false` leaves out the colour records.
    ///   - palette: replaces the default colour of individual slots. Entries for `pureWhite` and
    ///     `pureBlack` are ignored because those two are never registered.
    ///
    /// The end sentinel is never part of the list; write ``AssignmentRecord/endAssignment`` yourself
    /// once the batch has been answered.
    public static func standardSequence(
        includeColors: Bool = true,
        palette: [ColorId: RGB] = [:]
    ) -> [AssignmentRecord] {
        var records: [AssignmentRecord] = []
        var counter = 0
        func nextId() -> RequestId16 {
            counter += 1
            return RequestId16(counter)
        }

        records.append(.functionHid(
            requestId: nextId(), functionId: .volumeUp,
            usagePage: AssignmentRecord.hidPageKeyboard, usage: AssignmentRecord.hidUsageVolumeUp))
        records.append(.functionHid(
            requestId: nextId(), functionId: .volumeDown,
            usagePage: AssignmentRecord.hidPageKeyboard, usage: AssignmentRecord.hidUsageVolumeDown))
        for function in standardFunctions {
            records.append(.function(requestId: nextId(), functionId: function, mode: AssignmentRecord.modeDefault))
        }
        if includeColors {
            for slot in paletteSlots {
                records.append(.color(requestId: nextId(), colorId: slot, rgb: palette[slot] ?? slot.defaultRgb))
            }
        }
        return records
    }
}
