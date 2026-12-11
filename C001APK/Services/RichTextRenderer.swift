import CoolapkKit
import Foundation
import SwiftUI
import UIKit

@MainActor
public enum EmojiBundleStore {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 240
        return cache
    }()

    private static let inlineCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 240
        return cache
    }()

    private final class TextBox: NSObject {
        let text: Text
        init(_ text: Text) { self.text = text }
    }

    private static let richTextCache: NSCache<NSString, TextBox> = {
        let cache = NSCache<NSString, TextBox>()
        cache.countLimit = 400
        return cache
    }()

    public static func purgeCache() {
        cache.removeAllObjects()
        inlineCache.removeAllObjects()
        richTextCache.removeAllObjects()
    }

    public static let officialCoolapkNames: [String] = filterExistingNames([
        "[哈哈哈]", "[惊讶]", "[呲牙]", "[流泪]", "[可爱]", "[微笑]", "[呵呵]", "[撇嘴]", "[色]", "[傲慢]",
        "[疑问]", "[无语]", "[坏笑]", "[鄙视]", "[发怒]", "[爆怒]", "[托腮]", "[吐舌]", "[汗]", "[抠鼻]",
        "[亲亲]", "[喷血]", "[笑眼]", "[睡]", "[捂嘴笑]", "[再见]", "[可怜]", "[笑哭]", "[强]", "[弱]",
        "[抱拳]", "[ok]", "[嘿哈]", "[捂脸]", "[机智]", "[耶]", "[我最美]", "[酷]", "[黑线]", "[喷]",
        "[阴险]", "[难过]", "[委屈]", "[吃瓜]", "[喝酒]", "[噗]", "[微微一笑]", "[欢呼]", "[白眼]", "[耐克嘴]",
        "[t耐克嘴]", "[害羞]", "[无奈]", "[皱眉]", "[qqdoge]", "[发呆]", "[舒服]", "[懒得理]", "[不开心]", "[挑眉坏笑]",
        "[害怕]", "[哼唧]", "[挨打]", "[假笑]", "[偷看]", "[喝茶]", "[哦吼吼]", "[掩面笑]", "[表面哭泣]", "[表面开心]",
        "[滑稽]", "[流汗滑稽]", "[受虐滑稽]", "[cos滑稽]", "[斗鸡眼滑稽]", "[墨镜滑稽]", "[小嘴滑稽]",
        "[针不戳]", "[列文虎克]", "[真正的音乐]", "[感知不强]", "[给我整一个]", "[yyds]",
        "[doge]", "[doge笑哭]", "[doge呵斥]", "[doge原谅ta]", "[喵喵]", "[二哈]", "[二哈盯]",
        "[爱心]", "[心碎]", "[玫瑰]", "[凋谢]", "[菜刀]", "[牛啤]", "[py交易]", "[绿药丸]", "[红药丸]",
        "[酷安]", "[酷安钓鱼]", "[绿帽]", "[酷安绿帽]", "[火把]",
        "[夏阁艾迪剑]", "[下次一定]", "[酷安土豆]", "[头条通知书]"
    ])

    public static let officialNiuniuNames: [String] = filterExistingNames([
        "[牛牛阿巴]", "[牛牛财奴]", "[牛牛呲牙笑]", "[牛牛大喊]", "[牛牛戴耳机]", "[牛牛点赞]",
        "[牛牛恶心]", "[牛牛尴尬]", "[牛牛鬼脸]", "[牛牛害怕]", "[牛牛害羞]", "[牛牛挥手]",
        "[牛牛娇羞]", "[牛牛惊讶]", "[牛牛冷汗]", "[牛牛墨镜]", "[牛牛疲惫]", "[牛牛求饶]",
        "[牛牛认真脸]", "[牛牛伤心]", "[牛牛生病]", "[牛牛生气]", "[牛牛思考]", "[牛牛微笑]",
        "[牛牛委屈]", "[牛牛问号脸]", "[牛牛喜欢]", "[牛牛星星眼]", "[牛牛疑惑]", "[牛牛眨眼]",
        "[牛牛真香]", "[牛牛爆赞]"
    ])

    public static let officialCoinNames: [String] = filterExistingNames([
        "[酷币]", "[酷币1分]", "[酷币2分]", "[酷币5分]", "[酷币1毛]", "[酷币2毛]", "[酷币5毛]",
        "[酷币1块]", "[酷币2块]", "[酷币5块]", "[酷币10块]", "[酷币20块]", "[酷币50块]", "[酷币100块]",
        "[酷币1$]", "[酷币2$]", "[酷币5$]", "[酷币1€]", "[酷币2€]", "[酷币5€]",
        "[灰色酷币]", "[绿色酷币]", "[白纹酷币]",
        "[新酷币]", "[新币1分]", "[新酷币2分]", "[新酷币5分]", "[新酷币1毛]", "[新酷币2毛]", "[新酷币5毛]",
        "[新酷币1块]", "[新酷币2块]", "[新酷币5块]", "[新酷币10块]", "[新酷币20块]", "[新酷币50块]", "[新酷币100块]",
        "[新酷币1$]", "[新酷币2$]", "[新酷币5$]", "[新酷币1€]", "[新酷币2€]", "[新酷币5€]"
    ])

    public static let allNames: [String] = officialCoolapkNames + officialNiuniuNames + officialCoinNames

    private static let officialTokenSet: Set<String> = Set(allNames)

    private static let tokenAliases: [String: String] = [
        "[点赞]": "[牛牛点赞]",
        "[爆赞]": "[牛牛爆赞]",
        "[真香]": "[牛牛真香]",
        "[阿巴]": "[牛牛阿巴]",
        "[真不错]": "[针不戳]"
    ]

    public static func isOfficialEmojiToken(_ name: String) -> Bool {
        officialTokenSet.contains(name)
    }

    private static func filterExistingNames(_ names: [String]) -> [String] {
        names.filter { name in
            let file = name.hasSuffix(".png") ? String(name.dropLast(4)) : name
            return Bundle.main.url(forResource: file, withExtension: "png", subdirectory: "Emoji") != nil
                || Bundle.main.url(forResource: file, withExtension: "png") != nil
        }
    }

    public static func image(named name: String) -> UIImage? {
        let resolvedName = tokenAliases[name] ?? name
        if let cached = cache.object(forKey: resolvedName as NSString) { return cached }
        let file = resolvedName.hasSuffix(".png") ? String(resolvedName.dropLast(4)) : resolvedName
        guard let url = Bundle.main.url(forResource: file, withExtension: "png", subdirectory: "Emoji")
            ?? Bundle.main.url(forResource: file, withExtension: "png"),
            let image = UIImage(contentsOfFile: url.path) else {
            return nil
        }
        cache.setObject(image, forKey: resolvedName as NSString)
        return image
    }

    public static func inlineImage(named name: String, pointSize: CGFloat = 20) -> UIImage? {
        let key = "\(name)|\(Int(pointSize * 10))" as NSString
        if let cached = inlineCache.object(forKey: key) { return cached }
        guard let source = image(named: name) else { return nil }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: pointSize, height: pointSize))
        let rendered = renderer.image { _ in
            source.draw(in: CGRect(x: 0, y: 0, width: pointSize, height: pointSize))
        }
        let aligned = rendered
            .withRenderingMode(.alwaysOriginal)
            .withBaselineOffset(fromBottom: 4)
        inlineCache.setObject(aligned, forKey: key)
        return aligned
    }

    public static func richEmojiText(
        _ raw: String,
        emojiPointSize: CGFloat = 20,
        showEmoji: Bool = true,
        enableLinks: Bool = true
    ) -> Text {
        let cacheKey = "\(Int(emojiPointSize * 10))|\(showEmoji)|\(enableLinks)|\(raw)" as NSString
        if let cached = richTextCache.object(forKey: cacheKey) {
            return cached.text
        }
        let tokens = FeedHTMLParser.tokenize(raw)
        guard !tokens.isEmpty else { return Text("") }

        var combined = Text("")
        for token in tokens {
            switch token {
            case .newline:
                combined = Text("\(combined)\n")
            case let .emoji(name):
                if showEmoji, let emoji = inlineImage(named: name, pointSize: emojiPointSize) {
                    let imgText = Text(Image(uiImage: emoji))
                    combined = Text("\(combined)\(imgText)")
                } else {
                    combined = Text("\(combined)\(name)")
                }
            case let .text(content, bold, italic, strike, link):
                var piece: Text
                if enableLinks, let link, let resolved = resolveLinkURL(link) {
                    var attr = AttributedString(content)
                    attr.link = resolved
                    piece = Text(attr)
                } else {
                    piece = Text(content)
                }
                if bold { piece = piece.bold() }
                if italic { piece = piece.italic() }
                if strike { piece = piece.strikethrough() }
                combined = Text("\(combined)\(piece)")
            }
        }
        richTextCache.setObject(TextBox(combined), forKey: cacheKey)
        return combined
    }

    private static func resolveLinkURL(_ raw: String) -> URL? {
        if let url = URL(string: raw), url.scheme != nil {
            return url
        }
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "?&=#+"))
        if let encoded = raw.addingPercentEncoding(withAllowedCharacters: allowed),
           let custom = URL(string: "coolapk-internal://route?target=\(encoded)") {
            return custom
        }
        return nil
    }
}

@MainActor
public enum RichTextRenderer {
    private static let cache: NSCache<NSString, NSAttributedString> = {
        let cache = NSCache<NSString, NSAttributedString>()
        cache.countLimit = 400
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    public static func purgeCache() {
        cache.removeAllObjects()
    }

    public static func attributedString(
        html: String,
        fontSize: CGFloat,
        textColor: UIColor = .label,
        linkColor: UIColor = .tintColor,
        showEmoji: Bool = true
    ) -> NSAttributedString {
        let key = "\(Int(fontSize * 10))|\(showEmoji ? 1 : 0)|\(textColor.hash)|\(html.utf16.count)|\(html.hashValue)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let tokens = FeedHTMLParser.tokenize(html)
        let baseFont = UIFont.systemFont(ofSize: fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        paragraph.paragraphSpacing = 6

        let result = NSMutableAttributedString()

        for token in tokens {
            switch token {
            case .newline:
                result.append(NSAttributedString(string: "\n", attributes: [
                    .font: baseFont,
                    .foregroundColor: textColor,
                    .paragraphStyle: paragraph
                ]))

            case let .emoji(name):
                if showEmoji, let emojiImage = EmojiBundleStore.image(named: name) {
                    let attachment = NSTextAttachment()
                    attachment.image = emojiImage
                    let size = round(fontSize * 1.25)
                    let yOffset = round((baseFont.capHeight - size) / 2)
                    attachment.bounds = CGRect(x: 0, y: yOffset, width: size, height: size)
                    let attr = NSMutableAttributedString(attachment: attachment)
                    attr.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: attr.length))
                    result.append(attr)
                } else {
                    result.append(NSAttributedString(string: name, attributes: [
                        .font: baseFont,
                        .foregroundColor: textColor,
                        .paragraphStyle: paragraph
                    ]))
                }

            case let .text(text, bold, italic, strike, link):
                var traits: UIFontDescriptor.SymbolicTraits = []
                if bold { traits.insert(.traitBold) }
                if italic { traits.insert(.traitItalic) }
                let resolvedFont: UIFont
                if !traits.isEmpty, let descriptor = baseFont.fontDescriptor.withSymbolicTraits(traits) {
                    resolvedFont = UIFont(descriptor: descriptor, size: fontSize)
                } else {
                    resolvedFont = baseFont
                }

                var attrs: [NSAttributedString.Key: Any] = [
                    .font: resolvedFont,
                    .foregroundColor: textColor,
                    .paragraphStyle: paragraph
                ]
                if strike {
                    attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                }
                if let link, let resolvedURL = resolveLinkURL(link) {
                    attrs[.link] = resolvedURL
                    attrs[.foregroundColor] = linkColor
                }
                result.append(NSAttributedString(string: text, attributes: attrs))
            }
        }

        cache.setObject(result, forKey: key, cost: html.utf16.count * 2 + 256)
        return result
    }

    private static func resolveLinkURL(_ raw: String) -> URL? {
        if let url = URL(string: raw), url.scheme != nil {
            return url
        }
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "?&=#+"))
        if let encoded = raw.addingPercentEncoding(withAllowedCharacters: allowed),
           let custom = URL(string: "coolapk-internal://route?target=\(encoded)") {
            return custom
        }
        return nil
    }
}
