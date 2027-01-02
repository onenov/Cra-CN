import Foundation

extension TidyTabs {
    /// The title the model sorts a tab by: the one its row shows, which leaves out the site's name, without the count of
    /// new things a site puts first ("(3) "). A name you gave stays whole. Words that all of a site's tabs share pull them
    /// into one group: videos about different things ended in one called "YouTube" (#2974). Of the pairs the on-device
    /// model grouped on three made-up sets with many videos 72 % belonged together, and 96 % with these titles; four
    /// other sets went from 68 % to 82 % (macOS 26.7.5, 31 Dec 2026).
    public static func title(of item: SidebarItem) -> String {
        let shown = TidyTitleRules.arc.shown(item)
        guard item.title == nil, let count = shown.range(of: #"^\([0-9]+\+?\)\s+"#, options: .regularExpression),
              count.upperBound < shown.endIndex else { return shown }
        return String(shown[count.upperBound...])
    }
}
