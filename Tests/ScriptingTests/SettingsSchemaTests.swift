import Core
import Foundation
import Testing
@testable import Scripting

/// The list of settings that the Settings window shows: every key must be one that wm.config reads, with a range that it accepts.
@Suite("settings schema")
struct SettingsSchemaTests {
    private func accepts(_ descriptor: SettingDescriptor, _ value: SettingsValue) -> ConfigError? {
        var table: LuaValue = value.luaValue
        for key in descriptor.keys.reversed() { table = .table([key: table]) }
        var scratch = Settings()
        do { try applyConfig(table, to: &scratch) } catch let error as ConfigError { return error } catch { return ConfigError(message: "\(error)") }
        return nil
    }

    @Test func everyDefaultIsAValueThatTheConfigAccepts() {
        for descriptor in SettingsSchema.all {
            guard let value = descriptor.defaultValue else { continue }
            #expect(accepts(descriptor, value) == nil, "\(descriptor.path): \(accepts(descriptor, value)?.message ?? "")")
        }
    }

    @Test func theEndsOfEveryRangeAreAccepted() {
        for descriptor in SettingsSchema.all {
            switch descriptor.kind {
            case .int(let range):
                for value in [range.lowerBound, range.upperBound] {
                    #expect(accepts(descriptor, .scalar(.int(value))) == nil, "\(descriptor.path) \(value): \(accepts(descriptor, .scalar(.int(value)))?.message ?? "")")
                }
            case .number(let range):
                for value in [range.lowerBound, range.upperBound] {
                    #expect(accepts(descriptor, .scalar(.double(value))) == nil, "\(descriptor.path) \(value): \(accepts(descriptor, .scalar(.double(value)))?.message ?? "")")
                }
            case .choice(let options):
                for option in options {
                    #expect(accepts(descriptor, .scalar(.string(option))) == nil, "\(descriptor.path) \(option)")
                }
            case .bool:
                for flag in [true, false] { #expect(accepts(descriptor, .scalar(.bool(flag))) == nil, "\(descriptor.path)") }
            case .color:
                #expect(accepts(descriptor, .scalar(.string("#336699"))) == nil, "\(descriptor.path)")
            case .text:
                break
            }
        }
    }

    @Test func justOutsideARangeIsRefused() {
        for descriptor in SettingsSchema.all {
            switch descriptor.kind {
            case .int(let range):
                // Only the ranges that the parser also bounds above.
                if ["card.delay", "trackpad.fingers"].contains(descriptor.path) {
                    #expect(accepts(descriptor, .scalar(.int(range.upperBound + 1))) != nil, "\(descriptor.path)")
                }
            case .number(let range):
                if ["hud.duration", "tiling.split_ratio", "scrolling.default_width", "dim.amount", "trackpad.speed", "animations.fps"].contains(descriptor.path) {
                    #expect(accepts(descriptor, .scalar(.double(range.upperBound * 2 + 1))) != nil, "\(descriptor.path)")
                }
            default: break
            }
        }
    }

    @Test func everyPathIsUniqueAndHasATitle() {
        let paths = SettingsSchema.all.map(\.path)
        #expect(Set(paths).count == paths.count)
        for descriptor in SettingsSchema.all {
            #expect(!descriptor.title.isEmpty && !descriptor.group.isEmpty, "\(descriptor.path)")
        }
    }

    @Test func theSearchFindsASettingByItsTitleItsKeyOrItsPage() {
        #expect(SettingsSchema.search("smart gaps").map(\.path) == ["gaps.smart"])
        #expect(SettingsSchema.search("GAPS.inner").map(\.path) == ["gaps.inner"])
        #expect(SettingsSchema.search("trackpad pinch").map(\.path) == ["trackpad.pinch"])
    }

    @Test func theSearchFindsNothingWithoutWordsOrWithAnUnknownOne() {
        #expect(SettingsSchema.search("  ").isEmpty)
        #expect(SettingsSchema.search("gaps zebra").isEmpty)
    }

    @Test func everyPaneHasSettings() {
        for pane in SettingsPane.allCases { #expect(!SettingsSchema.descriptors(in: pane).isEmpty, "\(pane)") }
    }

    @Test func aDefaultThatWmSetsIsTheDefaultOfSettings() {
        #expect(SettingsSchema.descriptor(for: "gaps.inner")?.defaultValue == .scalar(.double(Double(Settings().gaps.inner))))
        #expect(SettingsSchema.descriptor(for: "layout")?.defaultValue == .scalar(.string(Settings().layout.rawValue)))
        #expect(SettingsSchema.descriptor(for: "appearance.theme")?.defaultValue == nil)
        #expect(SettingsSchema.descriptor(for: "border.active")?.defaultValue == .scalar(.string("#89b4fa")))
    }

    @Test func aColorIsWrittenAsHex() {
        #expect(SettingsSchema.hex(Color(red: 1, green: 0, blue: 0)) == "#ff0000")
        #expect(SettingsSchema.hex(Color(red: 0, green: 0, blue: 0, alpha: 0)) == "#00000000")
    }

    @Test func theGroupsKeepTheirOrder() {
        #expect(SettingsSchema.groups(in: .layout).map(\.title) == ["Layout", "Gaps", "Tiling", "Scrolling"])
    }
}
