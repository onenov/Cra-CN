import CraCore
import Foundation
import Testing

/// A space's own picture has its colours while its space is open and takes the theme's ink while it's closed, in two shades
/// when it's of several colours. A black, white or grey one is always in the ink.
struct SpaceIconTintTests {
    private func px(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) -> [UInt8] {
        // Premultiplied, as a bitmap holds it.
        [UInt8(Int(r) * Int(a) / 255), UInt8(Int(g) * Int(a) / 255), UInt8(Int(b) * Int(a) / 255), a]
    }

    @Test func aPictureWithSoftEdgesIsOfTheColourItsSolidPartsHave() {
        let logo = px(200, 30, 30, 120) + px(200, 30, 30, 255) + px(0, 0, 0, 0) + px(255, 255, 255, 10)
        #expect(SpaceIconTint.colors(rgba: logo) == .one)
        #expect(SpaceIconTint.colors(rgba: px(200, 30, 30, 255) + px(30, 30, 200, 255)) == .several)
        #expect(SpaceIconTint.colors(rgba: px(0, 0, 0, 0)) == .several)
    }

    /// A black that leans a little to green or navy is still one no dark theme could show.
    @Test func aNearlyGreyPictureIsNeutral() {
        #expect(SpaceIconTint.colors(rgba: px(42, 46, 40, 255)) == .neutral)
        #expect(SpaceIconTint.colors(rgba: px(20, 28, 60, 255)) == .neutral)
        #expect(SpaceIconTint.colors(rgba: px(255, 255, 255, 255)) == .neutral)
        #expect(SpaceIconTint.colors(rgba: px(20, 40, 110, 255)) == .one)
    }

    @Test func anotherPictureClearsTheTint() throws {
        var space = Space(id: UUID(), title: "S", emoji: "", theme: SpaceTheme(colors: ["#D1D1D6"], intensity: 0, noise: 0, appearance: "light"), favoritesContainerID: UUID(), pinnedContainerID: UUID(),
                          todayContainerID: UUID(), createdAt: Date())
        space.icon = SpaceIcon.image(Data([1]))
        space.iconImageTinted = true
        let saved = try JSONDecoder().decode(Space.self, from: JSONEncoder().encode(space))
        #expect(saved.iconImageTinted == true)
        space.icon = SpaceIcon.image(Data([2]))
        #expect(space.iconImageTinted == nil)
        space.iconImageTinted = true
        space.icon = SpaceIcon.symbol("star")
        #expect(space.iconImageTinted == nil)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3100"))
    func aPictureOfOneRealColourHasItWhileItsSpaceIsOpen() {
        let teal = SpaceIconTint.colors(rgba: px(43, 226, 199, 255))
        #expect(SpaceIconTint.style(teal, open: true) == .ownColors)
        #expect(SpaceIconTint.style(teal, open: false) == .ink)
    }

    @Test func aNeutralPictureStaysInTheInkAndOneOfSeveralColoursIsInTwoShadesWhileClosed() {
        #expect(SpaceIconTint.style(.neutral, open: true) == .ink)
        #expect(SpaceIconTint.style(.neutral, open: false) == .ink)
        #expect(SpaceIconTint.style(.several, open: true) == .ownColors)
        #expect(SpaceIconTint.style(.several, open: false) == .twoShades)
    }

    /// A red and white flag: red carries the full ink on a light theme, white on a dark one, and what's clear stays clear.
    @Test func twoShadesKeepAFlagsBandsApart() {
        let flag = px(216, 0, 39, 255) + px(255, 255, 255, 255) + px(0, 0, 0, 0)
        let light = SpaceIconTint.twoShades(rgba: flag, ink: (10, 20, 30, 255), dark: false)
        #expect(Array(light[0..<4]) == [10, 20, 30, 255])
        #expect(light[7] == 87)
        #expect(Array(light[8...]) == [0, 0, 0, 0])
        let dark = SpaceIconTint.twoShades(rgba: flag, ink: (255, 255, 255, 255), dark: true)
        #expect(Array(dark[4..<8]) == [255, 255, 255, 255])
        #expect(Array(dark[0..<4]) == [87, 87, 87, 87])
        // An ink that is itself half clear stays so.
        #expect(SpaceIconTint.twoShades(rgba: flag, ink: (255, 255, 255, 128), dark: true)[7] == 128)
    }

    /// Two blues that look alike still get the whole range, and a soft edge keeps its softness.
    @Test func twoShadesSpreadCloseColoursAndKeepSoftEdges() {
        let blues = px(40, 60, 200, 255) + px(60, 80, 220, 255) + px(60, 80, 220, 128)
        let out = SpaceIconTint.twoShades(rgba: blues, ink: (255, 255, 255, 255), dark: true)
        #expect(out[3] == 87)
        #expect(out[7] == 255)
        #expect((120...128).contains(out[11]))
    }

    @Test func twoShadesOfAnEmptyPictureAreEmpty() {
        #expect(SpaceIconTint.twoShades(rgba: px(0, 0, 0, 0), ink: (1, 2, 3, 255), dark: true) == [0, 0, 0, 0])
        #expect(SpaceIconTint.twoShades(rgba: [], ink: (1, 2, 3, 255), dark: false).isEmpty)
    }
}
